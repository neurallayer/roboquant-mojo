from roboquant.feed import Event
from roboquant.common import Float
from roboquant.asset import Asset
from roboquant.time import Timeframe, TimeSeries, Timestamp
from std.collections import Set


@fieldwise_init
struct HistoricFeed:
    """Feed that contains historic market data."""

    var events: List[Event]

    def __get_range(self, timeframe: Timeframe) -> Tuple[Int, Int]:
        var idx = 0
        var start = len(self.events)
        var end = len(self.events)
        while idx < len(self.events):
            if self.events[idx].time >= timeframe.start:
                start = idx
                break
            idx += 1
        while idx < len(self.events):
            if self.events[idx].time > timeframe.end:
                end = idx
                break
            idx += 1
        return start, end

    def play(
        self, timeframe: Optional[Timeframe] = None
    ) -> Span[Event, origin_of(self.events[0])]:
        """Return a Span of Events representing the generated feed."""
        if case .Some(tf) = timeframe:
            var idx = 0
            while idx < len(self.events):
                if self.events[idx].time >= tf.start:
                    return self.events[idx:]
                idx += 1
            return self.events[0:0]

        return self.events[:]

    def assets(self) -> Set[Asset]:
        """
        Return the set of assets in the feed.
        """
        var result = Set[Asset]()
        for evt in self.events:
            result.update({asset for asset in evt.market_data.keys()})
        return result^

    def timeframe(self) -> Timeframe:
        """Return the timeframe of the generated feed, which is
        determined by the timestamps of the first and last events.
        """
        if not self.events:
            return Timeframe.empty()
        return Timeframe(
            self.events[0].time, self.events[len(self.events) - 1].time, True
        )

    def count_items(self) -> Int:
        var sum_items = 0
        for evt in self.events:
            sum_items += len(evt.market_data)
        return sum_items

    def to_timeseries(self, asset: Asset) -> TimeSeries:
        """Convert the feed to a TimeSeries for the specified asset.

        Args:
            asset: The asset for which to create the TimeSeries.

        Returns:
            A TimeSeries containing the price data for the specified asset.
        """
        var l = len(self.events)
        var tl = List[Timestamp](capacity=l)
        var prices = List[Float](capacity=l)
        for evt in self.play():
            if case .Some(price) = evt.get_price(asset):
                tl.append(evt.time)
                prices.append(price)
        return TimeSeries.univariate(asset.symbol().to_string(), tl^, prices^)

