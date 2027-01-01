from std.time import perf_counter


from roboquant.feeds.random_walk import random_walk
from roboquant.feeds.historic_feed import HistoricFeed
from roboquant.trader import FlexTrader
from roboquant.broker import SimBroker
from roboquant.journal import EquityTracker
from roboquant.time import Timeframe, Duration
from roboquant.strategy import EMACrossOver
from roboquant import run
from max.algorithm import parallelize


from std.math import round


def _step(feed: HistoricFeed, tf: Timeframe):
    var strategy = EMACrossOver()
    var trader = FlexTrader()
    var broker = SimBroker()
    var journal = EquityTracker()

    var start = perf_counter()
    run(feed, strategy, trader, broker, journal, tf)
    var performance = journal.get_performance() * 100.0
    print(
        tf,
        "=>",
        round(perf_counter() - start, 4),
        "seconds, equity:",
        round(performance, 2),
        "%",
    )
   

def test_run() raises:
    # 10-minute bars for 26 years
    var feed = random_walk(
        start="2000-01-01", end="2026-01-01", step=Duration(minutes=60), n_assets=500
    )

    var tfs = feed.timeframe().split(6)

    # Simulate a sequential walk forward
    var start = perf_counter()
    for tf in tfs:
        _step(feed, tf)
    print("Total time sequential:", round(perf_counter() - start, 4), "seconds")

    # Simulate a parallel walk forward
    def __background(idx: Int) {tfs, feed}:
        var tf = tfs[idx]
        _step(feed, tf)

    var workers = len(tfs)
    start = perf_counter()
    parallelize(__background, len(tfs), workers)
    print("Total time parallel:", round(perf_counter() - start, 4), "seconds")

def main() raises:
    test_run()
