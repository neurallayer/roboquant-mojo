from std.time import perf_counter
from std.testing import (
    assert_equal,
    assert_true,
    assert_not_equal,
    assert_almost_equal,
    TestSuite,
)


from roboquant import run

from roboquant.feeds.random_walk import random_walk
from roboquant.feeds.random_walk import HistoricFeed
from roboquant.trader import FlexTrader
from roboquant.broker import SimBroker
from roboquant.journal import EquityTracker
from roboquant.time import Timeframe, Duration
from roboquant.strategy import EMACrossOver
from std.math import round


def _run(feed: HistoricFeed, tf:Timeframe) raises:
    var strategy = EMACrossOver()
    var trader = FlexTrader()
    var broker = SimBroker()
    var journal = EquityTracker()

   
    run(feed, strategy, trader, broker, journal, tf)
  
  

def test_run() raises:

    var feed = random_walk(
        start="2020-01-01", end="2026-01-01", step=Duration(days=1), n_assets=10
    )
   
    # Run over the entire feed timeframe
    _run(feed, feed.timeframe())

    # Simulate a walk forward
    for tf in feed.timeframe().split(4):
        _run(feed, tf)


comptime cases = __functions_in_module()
