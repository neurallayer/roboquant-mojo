from .asset import Asset
from .time import Timestamp, Timeframe, TimeSeries, UTCDateTime, Duration
from .common import Size, Float, float_from_size, float_from_string
from .money import Currency

from std.os import abort
from std.collections import Set
from std.os import listdir
from std.pathlib import Path
from std.logger import Logger
from std.memory import ArcPointer
from std.utils import Variant

comptime logger = Logger()


trait FeedCursor(Deinitable):

     def next[o: MutOrigin](ref[o] self) raises StopIteration -> ref[o] Event:
        ...


trait Feed:
    comptime Cursor: FeedCursor

    def play(self, timeframe: Optional[Timeframe] = None) -> Self.Cursor:
        ...


@fieldwise_init
struct Candle(Copyable, RegisterPassable):
    """A Candle represents the price movement of an asset over a specific period.
    It contains the open, high, low, close, and volume values for that period.

    Args
        open: The opening price of the asset.
        high: The highest price of the asset during the period.
        low: The lowest price of the asset during the period.
        close: The closing price of the asset.
        volume: The volume of the asset traded during the period.
    Returns:
        A Candle object.
    
    """

    var open: Float
    var high: Float
    var low: Float
    var close: Float
    var volume: Float

    def __init__(
        out self,
        open: StringSpan,
        high: StringSpan,
        low: StringSpan,
        close: StringSpan,
        volume: StringSpan,
    ) raises:
        """Create a Candle from string values (e.g. parsed from a CSV file).
        """
        self.open = float_from_string(open)
        self.high = float_from_string(high)
        self.low = float_from_string(low)
        self.close = float_from_string(close)
        self.volume = float_from_string(volume)

    def to_array(self) -> Array[Float, 5]:
        return [self.open, self.high, self.low, self.close, self.volume]

    def get_price(self, type: String = "DEFAULT") -> Float:
        """Get the price of the item based on the type."""
        match type:
            case "OPEN":
                return self.open
            case "HIGH":
                return self.high
            case "LOW":
                return self.low
            case _:
                return self.close

    def get_volume(self, type: String = "DEFAULT") -> Float:
        return self.volume


@fieldwise_init
struct Trade(Copyable, RegisterPassable):
    """A Trade represents the price and volume of a single trade.
    """

    var price: Float
    var volume: Float

    def get_price(self, type: String = "DEFAULT") -> Float:
        return Float(self.price)

    def get_volume(self, type: String = "DEFAULT") -> Float:
        return Float(self.volume)


@fieldwise_init
struct Quote(Copyable, RegisterPassable):
    """A quote represents the best bid and ask prices for an asset at a specific moment in time.
    """

    var ask_price: Float
    var ask_volume: Float
    var bid_price: Float
    var bid_volume: Float

    def get_price(self, type: String = "DEFAULT") -> Float:
        match type:
            case "ASK":
                return self.ask_price
            case "BID":
                return self.bid_price
            case _:
                return (self.ask_price + self.bid_price) / 2

    def get_volume(self, type: String = "DEFAULT") -> Float:
        match type:
            case "ASK":
                return self.ask_volume
            case "BID":
                return self.bid_volume
            case "AVG":
                return (self.ask_volume + self.bid_volume) / 2
            case _:
                return min(self.ask_volume, self.bid_volume)


@fieldwise_init
struct PriceItem(Copyable):
    """A PriceItem is a wrapper around the different types of price data that can be present in an event.
    Currently there is support for Candle, Quote, and Trade.
    """
    var asset: Asset
    var item: Variant[Candle, Quote, Trade]

    def get_price(self, type: String = "DEFAULT") -> Float:
        if self.item.isa[Candle]():
            return self.item[Candle].get_price(type)
        elif self.item.isa[Quote]():
            return self.item[Quote].get_price(type)
        else:
            return self.item[Trade].get_price(type)

    def get_volume(self, type: String = "DEFAULT") -> Float:
        if self.item.isa[Candle]():
            return self.item[Candle].get_volume(type)
        elif self.item.isa[Quote]():
            return self.item[Quote].get_volume(type)
        else:
            return self.item[Trade].get_volume(type)

    def isa[T: AnyType](self) -> Bool:
        return self.item.isa[T]()


@fieldwise_init
struct Event(Comparable, Copyable, Sized):
    var time: Timestamp
    var market_data: List[PriceItem]

    def __len__(self) -> Int:
        return len(self.market_data)

    @staticmethod
    def empty() -> Self:
        return Event(Timestamp.now(), [])

    def get_price(
        self, asset: Asset, type: String = "DEFAULT"
    ) -> Optional[Float]:
        for item in self.market_data:
            if item.asset == asset:
                return item.get_price(type)  
        return None

    def get_prices(
        self, type: String = "DEFAULT"
    ) -> List[Tuple[Asset, Float]]:
        var result = List[Tuple[Asset, Float]](capacity=len(self.market_data))
        for item in self.market_data:
            result.append((item.asset, item.get_price(type)))
        return result^

    def get_volume(
        self, asset: Asset, type: String = "DEFAULT"
    ) -> Optional[Float]:
        for item in self.market_data:
            if item.asset == asset:
                return item.get_volume(type)
        return None

    def get_volumes(
        self, type: String = "DEFAULT"
    ) -> List[Tuple[Asset, Float]]:
        var result = List[Tuple[Asset, Float]](capacity=len(self.market_data))
        for item in self.market_data:
            result.append((item.asset, item.get_volume(type)))
        return result^

    def __lt__(self, other: Event) -> Bool:
        return self.time < other.time

    def __gt__(self, other: Event) -> Bool:
        return self.time > other.time


 