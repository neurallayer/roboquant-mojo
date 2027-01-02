from roboquant.feed import Event, Feed, FeedCursor
from roboquant.common import Float
from roboquant.asset import Asset
from roboquant.time import Timeframe, TimeSeries, Timestamp
from std.collections import Set
from std.memory import ArcPointer


struct HistoricFeedCursor(FeedCursor):
    """Cursor for iterating over the events in a HistoricFeed."""
    var __events: ArcPointer[List[Event]]
    var __tf: Timeframe
    var __idx: Int

    def __init__(out self, var events: ArcPointer[List[Event]], var timeframe: Timeframe):
        self.__events = events
        self.__tf = timeframe
        self.__idx = 0

    def next[o: MutOrigin](ref[o] self) raises StopIteration -> ref[o] Event:
        while self.__idx < len(self.__events[]):
            ref evt = self.__events[][self.__idx]
            self.__idx += 1
            if evt.time in self.__tf: 
                return Pointer(to=evt).unsafe_origin_cast[o]()[]
            elif evt.time > self.__tf:
                break
      
        raise StopIteration()


struct HistoricFeed(Feed):
    """Feed that contains historic market data in memory, used for back-testing."""

    comptime Cursor: FeedCursor = HistoricFeedCursor

    var events:  ArcPointer[List[Event]]

    def __init__(out self, var events: List[Event]):
        self.events = ArcPointer(events^)

    def play(self, timeframe: Timeframe) -> Self.Cursor:
        return HistoricFeedCursor(self.events, timeframe)

    def __len__(self) -> Int:
        return len(self.events[])

    def assets(self) -> Set[Asset]:
        """
        Return the set of assets in the feed.
        """
        var result = Set[Asset]()
        for evt in self.events[]:
            result.update({item.asset for item in evt.market_data})
        return result^

    def timeframe(self) -> Timeframe:
        """Return the timeframe of the generated feed, which is
        determined by the timestamps of the first and last events.
        """
        if not self.events[]:
            return Timeframe.empty()
        return Timeframe(
            self.events[][0].time, self.events[][len(self.events[]) - 1].time, True
        )

    def count_items(self) -> Int:
        var sum_items = 0
        for evt in self.events[]:
            sum_items += len(evt.market_data)
        return sum_items

    def to_timeseries(self, asset: Asset, timeframe: Timeframe = Timeframe.INFINITY) -> TimeSeries:
        """Convert the feed to a TimeSeries for the specified asset.

        Args:
            asset: The asset for which to create the TimeSeries.
            timeframe: Optional timeframe.

        Returns:
            A TimeSeries containing the price data for the specified asset.
        """
        var l = len(self.events[])
        var tl = List[Timestamp](capacity=l)
        var prices = List[Float](capacity=l)
        var cursor = self.play(timeframe)
        try:
            while True:
                ref evt = cursor.next()
                if evt.time in timeframe:
                    if case .some(price) = evt.get_price(asset):
                        tl.append(evt.time)
                        prices.append(price)
        except StopIteration:
            pass
      
        return TimeSeries.univariate(asset.symbol().to_string(), tl^, prices^)

