from .money import Currency, Wallet, Amount
from .time import Timestamp
from .asset import Asset
from .instruction import Instruction, OrderInstruction, TIF, Info
from .common import Size, Float
from std.os import abort
from .instruction import ModifyInstruction, CancelInstruction
from std.hash import Hasher


@always_inline
def sum[T:Deinitable, //, f: def(T) thin -> Amount](list: List[T]) -> Wallet:
    var result = Wallet()
    for elem in list:
        result.deposit(f(elem))
    return result^


@fieldwise_init
struct Execution(Copyable, Writable):
    """Represents a single execution with an asset, size, price, and realized PnL value.

    Attributes:
        asset: The underlying asset of the trade.
        size: The size of the fill.
        price: The execution price of the fill.
        pnl: The realized Profit and Loss value of the trade, typically denoted in 
            the same currency as the asset.
        time: The time the trade was executed.
    """

    var asset: Asset
    var size: Size
    var price: Float
    var pnl: Amount
    var time: Timestamp

    def value(self) -> Amount:
        """Return the total value amount of the trade."""
        return self.asset.value(self.size, self.price)


struct Position(Copyable, Writable):
    """
    Represents a position in a specific asset, including the size, average price, and market price.

    Attributes:
        asset: The underlying asset of the position.
        size: The size of the position.
        avg_price: The average price at which the position was acquired.
        mkt_price: The current market price of the asset.
        info: Additional information about the position.
    """

    var asset: Asset
    var size: Size
    var avg_price: Float
    var mkt_price: Float
    var info: Info

    def __init__(out self, asset: Asset, size: Size, avg_price: Float = 0.0, mkt_price: Float = 0.0, var info: Info = Info()):
        self.asset = asset
        self.size = size
        self.avg_price = avg_price
        self.mkt_price = mkt_price
        self.info = info^

    @staticmethod
    def zero(asset: Asset) -> Position:
        """Create a zero position for the provided asset."""
        return Position(asset, Size(), 0, 0)

    def __iadd__(mut self, other: Size) -> None :
        try:
            self.size += other
        except:
            abort()

    def mkt_value(self) -> Amount:
        """The market value amount of the position."""
        return self.asset.value(self.size, self.mkt_price)

    def exposure(self) -> Amount:
        """The absolute market value amount of the position."""
        return self.asset.value(abs(self.size), self.mkt_price)

    def pnl(self) -> Amount:
        """The unrealized Profit and Loss amount by this position."""
        return self.asset.value(self.size, self.mkt_price - self.avg_price)

    def close_with_order(self, limit: Optional[Float] = None, tif: TIF = TIF.GTC) -> Instruction:
        """Create an order to close this position. If a limit price is provided, the order will be a limit order, otherwise a market order.

        Args:
            limit: The optional limit price for the order.
            tif: The time in force for the order.

        Returns:
            An Instruction instance representing the order to close this position.
        """
        return Instruction.New(OrderInstruction(self.asset, -self.size, limit ,tif, self.info.copy()))



struct Order(Equatable & Hashable & Copyable):
    """
    An Order represents an order that has been submitted to the market. It contains information about
    the order's status, including its unique identifier, the amount filled, and the time of execution.

    Attributes:
        id: A unique identifier for the order.
        asset: The underlying asset of the order.
        size: The size of the order.
        limit: Optionally a limit price for the order. If not set, the order is handled as a market order.
        tif: Time In Force, which specifies how long the order remains active before it is executed or expires.
        info: Arbitrary info included in the order. Typically only used by a broker implementation.
        fill: The size of the order that has been filled.
        time: The time the order was first submitted.
    """

    var id: String
    var asset: Asset
    var size: Size
    var limit: Optional[Float]
    var tif: TIF
    var info: Info
    var fill: Size
    var time: Optional[Timestamp]

    def __init__(
        out self,
        id: String,
        asset: Asset,
        size: Size,
        limit: Optional[Float] = None,
        tif: TIF = TIF.GTC,
        var info: Info = Info(),
    ):
        """Initialize an Order with a unique identifier and the order details.

        Args:
            id: A unique identifier for the order.
            asset: The underlying asset of the order.
            size: The size of the order.
            limit: Optionally a limit price for the order. If not set, the order is a market order.
            tif: Time In Force, either DAY or GTC.
            info: Additional info included in the order.
        """
        self.id = id
        self.asset = asset
        self.size = size
        self.limit = limit
        self.tif = tif
        self.info = info^
        self.fill = Size()
        self.time = None

    def __init__(out self, id: String, order: OrderInstruction):
        """Initialize an Order from an OrderInstruction.

        Args:
            id: A unique identifier for the order.
            order: The OrderInstruction whose fields are used to initialize this order.
        """
        self.id = id
        self.asset = order.asset
        self.size = order.size
        self.limit = order.limit
        self.tif = order.tif
        self.info = order.info.copy()
        self.fill = Size()
        self.time = None

    def is_buy(self) -> Bool:
        """
        True if this is a BUY order, False otherwise.
        """
        return self.size > 0

    def is_sell(self) -> Bool:
        """
        True if this is a SELL order, False otherwise.
        """
        return self.size < 0

    def __eq__(self, other: Order) -> Bool :
        return self.id == other.id

    def __hash__[T: Hasher](self, mut hasher: T) -> None:
        self.id.__hash__(hasher)
    
    def remaining(self) -> Size:
        """Return the remaining size of the order that has not been filled yet."""
        try:
            return self.size - self.fill
        except:
            abort("Error calculating remaining size of the order.")

    def remaining_value(self, price: Float) -> Amount:
        """Return the remaining value of the order that has not been filled yet."""
        if self.limit:
            return self.asset.value(self.remaining(), self.limit.value())
        else:
            return self.asset.value(self.remaining(), price)

    def cancel(self) -> CancelInstruction:
        """Create a cancellation order for this order."""
        return CancelInstruction(self.id)

    def modify(self, size: Optional[Size], limit: Optional[Float]) -> ModifyInstruction:
        """Create a modify order. You can modify the size and/or limit of an existing order.
        If a value is not provided, the existing value will be retained. This doesn't change the original order,
        but creates a new ModifyInstruction instance that can be submitted to the broker.

        Args:
            size: The new size for the order. If None, the existing size will be retained.
            limit: The new limit price for the order. If None, the existing limit will be retained.

        Returns:
            A modify Order instance with the modified size and/or limit.
        """    
        return ModifyInstruction(self.id, size, limit)

    
    def is_executable(self, price: Float) -> Bool:
        """Will this order execute given the provided price. A market order will
        always execute, a limit order only if the price is right.

        Args:
            price: The current market price to check against the order's limit.

        Returns:
            True if the order can be executed at the given price, False otherwise.
        """
        if self.limit is None:
            return True
        
        var limit = self.limit.value()
        return price <= limit if self.is_buy() else price >= limit


@fieldwise_init
struct Account(Writable, Copyable):
    """Represents a trading account with positions, orders, fills, buying power, and cash.

    Attrs:
        last_update: The timestamp of the last update to the account.
        positions: A list of open positions in the account. Support for both hedging and non-hedging accounts
        is provided, allowing for multiple positions in the same asset.
        orders: A list of open orders in the account. Only orders that are not yet completely filled and not yet 
            have expired, are included in this list.
        buying_power: The available buying power in the account.
        cash: The cash balance in the account.
        executions: A list of (partial) order executions during the last step.
    """

    var last_update: Timestamp
    var positions: List[Position]
    var orders: List[Order]
    var buying_power: Amount
    var cash: Wallet
    var executions: List[Execution]

    def base_currency(self) -> Currency:
        """Return the base currency of the account."""
        return self.buying_power.currency

    def mkt_value(self) -> Wallet:
        """The total market value of the open positions."""
        var result = Wallet()
        for p in self.positions:
            result += p.mkt_value()
        return result^

    def exposure(self) -> Wallet:
        """The total market value of the open positions."""
        var result = Wallet()
        for p in self.positions:
            result += p.exposure()
        return result^

    def get_position_size(self, asset: Asset) -> Size:
        """Return the netting position size for an asset.

        Args:
            asset: The asset for which to calculate the netting size.
        """

        try:
            var position_sizes = [p.size for ref p in self.positions if p.asset == asset]
            var total = Size()
            for size in position_sizes:
                total += size
            return total
        except:
            abort("Couldn't calculate position size")

    def get_position_value(self, asset: Asset, price: Float) -> Amount:
        """Return the netting position value for an asset denoted in the currency
        of the underlying asset.

        Args:
            asset: The asset for which to calculate the netting value.
            price: The price to use.

        Returns:
            The netting Amount.
        """
        return asset.value(self.get_position_size(asset), price)

    def has_order(self, asset: Asset) -> Bool:
        """Returns true is there are one or more orders for the provided asset,
        false otherwise.
        
        Args:
            asset: The asset to check for orders.

        Returns:
            True if there are one or more orders for the provided asset, False otherwise.
        """
        for ticket in self.orders:
            if ticket.asset == asset:
                return True
        return False

    def unrealized_pnl(self) -> Wallet:
        """The total unrealized Profit & Loss hold by the open positions."""
        var result = Wallet()
        for p in self.positions:
            result += p.pnl()
        return result^

    def realized_pnl(self) -> Wallet:
        """The realized Profit & Loss made by executed fills.
        Note that these are only the fills since the last sync.
        """
        return sum[lambda (t: Execution) -> Amount : t.pnl](self.executions)

    def equity(self) -> Wallet:
        """The total equity of the account, which is the sum of cash and
        market value of positions."""
        return self.mkt_value() + self.cash

    def write_to(self, mut writer: Some[Writer]):
        writer.write("last update : ", self.last_update.format())
        writer.write("\ncash        : ", self.cash)
        writer.write("\nbuying power: ", self.buying_power)
        writer.write("\nequity      : ", self.equity())

        writer.write("\npositions   : ")
        for pos in self.positions:
            writer.write(pos.size, "@", pos.asset.symbol(), " ")
        else:
            writer.write("none")
 
        writer.write("\norders      : ")
        for order in self.orders:
            writer.write(order.size, "@", order.asset.symbol(), " ") 
        else:
            writer.write("none")

        writer.write("\ntrades      : ")
        for fill in self.executions:
            writer.write(fill.size, "@", fill.asset.symbol(), " ") 
        else:
            writer.write("none")

        writer.write("\n")

    def close_with_orders(self, asset: Asset, limit: Optional[Float] = None, tif: TIF = TIF.GTC) -> List[Instruction]:
        """Create orders to close all open positions for the provided asset.
        If a limit price is provided, the orders will be limit orders, otherwise market orders.
        
        Args:
            asset: The asset to close positions for.
            limit: The optional limit price for the orders.
            tif: The time in force for the orders.

        Returns:
            A list of orders to close all open positions for the provided asset.
        """
        var result = List[Instruction]()
        for pos in self.positions:
            if pos.asset == asset:
                result.append(pos.close_with_order(limit, tif))
        return result^

        
