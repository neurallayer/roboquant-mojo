from roboquant.feed import random_walk
from roboquant.strategy import EMACrossOver
from roboquant.trader import FlexTrader
from roboquant.broker import SimBroker
from roboquant.journal import EquityTracker, Printer
from roboquant.time import Duration
from roboquant.run import run

def main() raises:
    # Create a random-walk feed with daily bars from 2020-01-01 to 2026-01-01
    var feed = random_walk(start="2020-01-01", end="2026-01-01")
    print("Feed timeframe:", feed.timeframe(), "assets:", len(feed.assets()))

    var strategy = EMACrossOver()   # strategy
    var trader = FlexTrader()       # trader
    var broker = SimBroker()        # broker (starts with 100k USD)
    var journal = EquityTracker()    # journal

    run(feed, strategy, trader, broker, journal)
    
    journal.print_performance(duration=Duration(days=366))  # print performance over per year