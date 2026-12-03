from .asset import Asset
from .money import Amount
from std.os import abort
from .common import Size, Float
from .time import Timestamp
from std.utils import Variant
from std.hash import Hasher


comptime Info = Dict[String, String]

@fieldwise_init
struct TIF(ImplicitlyCopyable, Writable, Equatable):
    """
    Until Mojo supports enums, this struct is used to represent the Time In Force (TIF) of an order.
    TIF specifies how long an order remains active before it is executed or expires.
    @TODO replace with an enum once Mojo supports enums.

    Attributes:
        DAY (TIF): The order is valid for the current trading day and will expire at the end of the day if not executed.
        GTC (TIF): The order remains active until it is explicitly cancelled by the trader, regardless of the trading day.
    """

    comptime DAY = Self(0)
    """Valid for the day."""

    comptime GTC = Self(1)
    """Valid until Cancelled."""

    var value : Int

    def write_to(self, mut writer: Some[Writer]):
        if self == Self.DAY:
            writer.write("DAY")
        elif self == Self.GTC:
            writer.write("GTC")
        else:
            writer.write("Unknown TIF")

struct NewOrder(Copyable, Writable):
    """
    A new order represents a request to buy or sell a specific asset in the market.

    Attributes:
        asset: The underlying asset of the order.
        size: The size of the order.
        limit: Optionally a limit price for the order. If not set, the order is handled as a market order.
        tif: Time In Force, which specifies how long the order remains active before it is executed or expires.
        info: Arbitrary info included in the order. Typically only used by a broker implementation.
    """

    var asset: Asset
    """The underlying asset of the order."""

    var size: Size
    """The size of the order."""

    var limit: Optional[Float]
    """Optionally a limit price for the order.
    If not set, the order is processed as a market order.
    """

    var tif: TIF
    """Time In Force, either DAY or GTC."""

    var info: Info
    """Additional info included in the order. Typically only used by a broker implementation.
    """

    def __init__(out self, asset: Asset, size: Size, limit: Optional[Float], tif: TIF, var info: Info = Info()):
        self.asset = asset
        self.size = size
        self.limit = limit
        self.tif = tif
        self.info = info^

@fieldwise_init
struct CancelOrder(Copyable, Writable):
    """Cancel an existing order."""
    var id: String

@fieldwise_init
struct ModifyOrder(Copyable, Writable):
    var id: String
    var size: Optional[Size]
    var limit: Optional[Float]


comptime OrderVariant = Variant[NewOrder, CancelOrder, ModifyOrder]

@fieldwise_init
struct Order(Copyable & Writable):
    """
    An order can be a new order, a cancel order, or a modify order. 
    This struct acts as a wrapper around the different order types, allowing for a unified interface to handle various order operations.

    Attributes:
        variant: The underlying order variant, which can be a NewOrder, CancelOrder, or ModifyOrder.
    """

    var variant : OrderVariant

    @staticmethod
    def market_order(asset: Asset, size: Size, tif: TIF = TIF.GTC) -> Self:
        """Create a new Market Order of the provided size for the given asset. A market order will be executed at the current market price.
        
        Args:
            asset: The asset to trade.
            size: The size of the order. Positive for buy, negative for sell.
            tif: Time In Force, either DAY or GTC. Defaults to GTC.

        Returns:
            An Order instance representing the market order.
        """
        return Self(NewOrder(asset, size, None, tif))

    @staticmethod
    def limit_order(asset: Asset, size: Size, limit: Float, tif: TIF = TIF.GTC) -> Self:
        """Create a new Limit Order.

        Args:
            asset: The asset to trade.
            size: The size of the order. Positive for buy, negative for sell.
            limit: The limit price for the order.
            tif: Time In Force, either DAY or GTC. Defaults to GTC.

        Returns:
            An Order instance representing the limit order.
        """
        return Self(NewOrder(asset, size, limit, tif))

    def is_new_order(self) -> Bool:
        return self.variant.isa[NewOrder]()

    def get_new_order(self) -> Optional[NewOrder]:
        """Return the NewOrder variant if this order is a new order, otherwise return None."""

        if self.is_new_order():
            return self.variant[NewOrder].copy()
        return None

    def isa[T: AnyType](self) -> Bool:
        return self.variant.isa[T]()


struct OrderTicket(Equatable & Hashable & Copyable):
    """
    An OrderTicket represents an order that has been submitted to the market. It contains information about
    the order's status, including its unique identifier, the amount filled, and the time of execution.
    """

    var id: String
    var fill: Size
    var time: Optional[Timestamp]
    var order: NewOrder

    def __init__(out self, id: String, var order: NewOrder):
        """Initialize an OrderTicket with a unique identifier and the associated NewOrder.
        
        Args:
            id: A unique identifier for the order ticket.
            order: The NewOrder associated with this ticket.
        """
        self.id = id
        self.fill = 0
        self.time = None
        self.order = order^

    def is_buy(self) -> Bool:
        """
        True if this is a BUY order, False otherwise.
        """
        return self.order.size > 0

    def is_sell(self) -> Bool:
        """
        True if this is a SELL order, False otherwise.
        """
        return self.order.size < 0

    def __eq__(self, other: OrderTicket) -> Bool :
        return self.id == other.id

    def __hash__[T: Hasher](self, mut hasher: T) -> None:
        self.id.__hash__(hasher)
    
    def remaining(self) -> Size:
        """Return the remaining size of the order that has not been filled yet."""
        try:
            return self.order.size - self.fill
        except:
            abort("Error calculating remaining size of the order.")

    def remaining_value(self, price: Float) -> Amount:
        """Return the remaining value of the order that has not been filled yet."""
        if self.order.limit:
            return self.order.asset.value(self.remaining(), self.order.limit.value())
        else:
            return self.order.asset.value(self.remaining(), price)

    def cancel(self) -> CancelOrder:
        """Create a cancellation order for this order."""
        return CancelOrder(self.id)

    def modify(self, size: Optional[Size], limit: Optional[Float]) -> ModifyOrder:
        """Create a modify order. You can modify the size and/or limit of an existing order.
        If a value is not provided, the existing value will be retained. This doesn't change the original order,
        but creates a new ModifyOrder instance that can be submitted to the broker.

        Args:
            size: The new size for the order. If None, the existing size will be retained.
            limit: The new limit price for the order. If None, the existing limit will be retained.

        Returns:
            A modify Order instance with the modified size and/or limit.
        """    
        return ModifyOrder(self.id, size, limit)

    
    def is_executable(self, price: Float) -> Bool:
        """Will this order execute given the provided price. A market order will
        always execute, a limit order only if the price is right.

        Args:
            price: The current market price to check against the order's limit.

        Returns:
            True if the order can be executed at the given price, False otherwise.
        """
        if self.order.limit is None:
            return True
        
        var limit = self.order.limit.value()
        return price <= limit if self.is_buy() else price >= limit

