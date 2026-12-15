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

struct OrderInstruction(Copyable, Writable):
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
struct CancelInstruction(Copyable, Writable):
    """Cancel an existing order."""
    var id: String

@fieldwise_init
struct ModifyInstruction(Copyable, Writable):
    var id: String
    var size: Optional[Size]
    var limit: Optional[Float]


comptime OrderVariant = Variant[OrderInstruction, CancelInstruction, ModifyInstruction]

@fieldwise_init
struct Instruction(Copyable & Writable):
    """
    An instruction can be a new order, a cancel order, or a modify order.
    This struct acts as a wrapper around the different instruction types, allowing for a unified interface to handle various order operations.

    Attributes:
        variant: The underlying order variant, which can be an OrderInstruction, CancelInstruction, or ModifyInstruction.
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
            An Instruction instance representing the market order.
        """
        return Self(OrderInstruction(asset, size, None, tif))

    @staticmethod
    def limit_order(asset: Asset, size: Size, limit: Float, tif: TIF = TIF.GTC) -> Self:
        """Create a new Limit Order.

        Args:
            asset: The asset to trade.
            size: The size of the order. Positive for buy, negative for sell.
            limit: The limit price for the order.
            tif: Time In Force, either DAY or GTC. Defaults to GTC.

        Returns:
            An Instruction instance representing the limit order.
        """
        return Self(OrderInstruction(asset, size, limit, tif))

    def is_new_order(self) -> Bool:
        return self.variant.isa[OrderInstruction]()

    def get_new_order(self) -> Optional[OrderInstruction]:
        """Return the OrderInstruction variant if this order is a new order, otherwise return None."""

        if self.is_new_order():
            return self.variant[OrderInstruction].copy()
        return None

    def isa[T: AnyType](self) -> Bool:
        return self.variant.isa[T]()
