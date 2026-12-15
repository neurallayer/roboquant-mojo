from .instruction import (
    OrderInstruction,
    Instruction,
    TIF,
    Size,
    CancelInstruction,
    ModifyInstruction,
)
from .common import Float, float_from_size
from .account import Account, Position, Execution, Order
from .money import (
    Wallet,
    Amount,
    Currency,
    Converter,
    CurrencyConverter,
    NoConverter,
)
from .asset import Asset
from .feed import Event
from .time import Timestamp, Duration
from std.logger import Logger
from std.os import abort

comptime logger = Logger()


trait Broker:
    """Broker if responsible for placing orders at the real broker and communicating
    back the latest state through the account object.

    Brokers are not copyable, since they typically hold connections
    to a real brokers API end-points."""

    def submit(mut self, orders: List[Instruction]) -> None:
        """Submit zero or more orders at the broker."""
        ...

    def sync(mut self, event: Event) -> Account:
        """Synchronize with the broker and return the updated account."""
        ...


struct SimBroker[T: CurrencyConverter](Broker):
    """A simulated broker that tracks positions and a virtual cash wallet
    while simulating a market place."""

    var orders: List[Order]
    var positions: Dict[Asset, Position]
    var cash: Wallet
    var base_currency: Currency
    var order_id: Int
    var tz_offset: Duration
    var fee_pct: Float
    var converter: Self.T

    def __init__(
        out self,
        deposit: Amount = Amount(Currency.USD, 100_000),
        tz_offset: Duration = Duration(),
        fee_pct: Float = 0.0,
        var currency_converter: Self.T = NoConverter(),
    ):
        self.orders = []
        self.positions = {}
        self.cash = Wallet(deposit)
        self.base_currency = deposit.currency
        self.order_id = 0
        self.tz_offset = tz_offset.copy()
        self.fee_pct = fee_pct
        self.converter = currency_converter^

    def submit(mut self, orders: List[Instruction]) -> None:
        for order in orders:
            ref variant = order.variant

            if variant.isa[OrderInstruction]():
                self.order_id += 1
                var id = String(self.order_id)
                self.orders.append(Order(id, variant[OrderInstruction].copy()))
            elif variant.isa[CancelInstruction]():
                ref id = variant[CancelInstruction].id
                if not self.__remove_order(id):
                    logger.warning("Couldn't find cancelled order")
            else:
                ref mo = variant[ModifyInstruction]
                if not self.__modify_order(mo.id, mo.size, mo.limit):
                    logger.warning("Couldn't find modify order")

    def __modify_order(
        mut self, id: String, size: Optional[Size], limit: Optional[Float]
    ) -> Bool:
        for i in range(len(self.orders)):
            if self.orders[i].id == id:
                if case .Some(size) = size:
                    self.orders[i].order.size = size
                if case .Some(limit) = limit:
                    self.orders[i].order.limit = limit
                return True
        return False

    def __remove_order(mut self, id: String) -> Bool:
        for i in range(len(self.orders)):
            if self.orders[i].id == id:
                _ = self.orders.pop(i)
                return True
        return False

    def __has_expired(self, ticket: Order, time: Timestamp) -> Bool:
        match ticket.order.tif:
            case TIF.GTC:
                return False
            case TIF.DAY:
                return not time.same_day(ticket.time.value(), self.tz_offset)
            case _:
                logger.error("Unknown TIF:", ticket.order.tif)
                return False

    def __close_position(mut self, pos: Position):
        try:
            var _ = self.positions.pop(pos.asset)
        except:
            pass

    def __update_position(
        mut self, asset: Asset, fill: Size, price: Float
    ) raises -> Amount:
        """update position based on a fill and return the realized pnl"""
        if fill.is_zero():
            return Amount(asset.currency(), 0.0)

        var pos = self.positions.get(asset, Position.zero(asset))

        var new_size = pos.size + fill
        var avg_price: Float
        var pnl: Amount

        # position increase
        if (pos.size >= 0 and fill > 0) or (pos.size <= 0 and fill < 0):
            avg_price = (
                pos.avg_price * float_from_size(pos.size) + price * float_from_size(fill)
            ) / float_from_size(new_size)
            pnl = Amount(asset.currency(), 0)

        # position decrease
        elif (pos.size >= 0 and new_size > 0) or (
            pos.size <= 0 and new_size < 0
        ):
            avg_price = pos.avg_price
            # Realized pnl on closing part of a position is `-fill * (price - avg)`:
            # `fill` (the change applied to `pos.size`) has the OPPOSITE sign to
            # `pos.size` on a reduction, so it must be negated. Using `+fill` here
            # inverted the sign for partial closes (full closes/switches go to the
            # `else` branch below and already use `pos.size`).
            pnl = asset.value(-fill, price - pos.avg_price)

        # close or switch position side
        else:
            avg_price = price
            pnl = asset.value(pos.size, price - pos.avg_price)

        if new_size:
            self.positions[asset] = Position(
                asset, new_size, avg_price, price
            )
        else:
            self.__close_position(pos)

        return pnl

    def __process_orders(mut self, ref event: Event) raises -> List[Execution]:
        if not self.orders:
            return []

        var executions = List[Execution]()
        var orders = List[Order]()

        for ref ticket in self.orders:
            if ticket.remaining().is_zero():
                continue

            if not ticket.time:
                ticket.time = event.time
            elif self.__has_expired(ticket, event.time):
                continue

            ref order = ticket.order
            if case .Some(price) = event.get_price(order.asset):
                if ticket.is_executable(price):
                    # SimBroker fills the entire remaining size (all-or-nothing).
                    # `executed` (== `ticket.remaining()`) is the change applied to
                    # the position AND recorded on the `Execution` AND used for cash
                    # AND added to `ticket.fill`. (`order.size` happens to equal
                    # `executed` here only because `ticket.fill` starts at 0.)
                    var executed = ticket.remaining()
                    var pnl = self.__update_position(
                        order.asset.copy(), executed, price
                    )
                  
                    var execution = Execution(
                        order.asset, executed, price, pnl, event.time
                    )
          
                    if self.fee_pct != 0.0:
                        var fee = abs(execution.value()) * self.fee_pct
                        self.cash.withdraw(fee)
                        execution.pnl.value -= fee.value
 
                    self.cash.withdraw(execution.value())
                    executions.append(execution^)
                    # 1.17: actually record the fill so `remaining()` reflects it.
                    ticket.fill += executed
                    # ticket is now fully filled -> drop it (not re-queued)
                    continue

            orders.append(ticket.copy())

        self.orders = orders^
        return executions^

    def __exposure_short_positions(self) -> Wallet:
        var result = Wallet()
        for item in self.positions.items():
            ref pos = item.value
            if pos.size < 0:
                var amt = item.key.value(-pos.size, pos.mkt_price)
                result.deposit(amt)
        return result^

    def sync(mut self, event: Event) -> Account:
        try:
            # process the open orders
            var executions = self.__process_orders(event)

            # update the market price of the positions based on the latest prices from the event
            for ref pos in self.positions.values():
                if case .Some(price) = event.get_price(pos.asset):
                    pos.mkt_price = price

            var bp = self.cash - self.__exposure_short_positions()
            var bp_amt = bp.convert_to(
                self.base_currency, event.time, self.converter
            )

            return Account(
                last_update=event.time,
                positions=List(self.positions.values()),
                orders=self.orders.copy(),
                buying_power=bp_amt,
                cash=self.cash.copy(),
                executions=executions^,
            )
        except e:
            abort(String(e))
