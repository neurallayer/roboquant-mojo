from std.time import perf_counter


from roboquant import csv_feed, csv_feed_parallel, FlexTrader, SimBroker, Timeframe, run
from roboquant.journal import EquityTracker
from roboquant.strategy import EMACrossOver
from std.math import round
from std.os.path import expanduser, exists


def csv_sequential() raises:  
    var dir = expanduser("~/data/daily/us/nasdaq stocks")
    if not exists(dir):
        print("skipping test, no data available")
        return

    var start = perf_counter()
    var feed = csv_feed(dir, extension=".txt")
    var end = perf_counter()
    print(
        feed.timeframe(),
        "=>",
        round(end - start, 4),
        "seconds sequential, assets:",
        len(feed.assets()),
    )


def csv_parallel() raises:   
    var dir = expanduser("~/data/daily/us/nasdaq stocks")
    if not exists(dir):
        print("skipping test, no data available")
        return

    var start = perf_counter()
    var feed = csv_feed_parallel(dir, extension=".txt")
    var end = perf_counter()
    print(
        feed.timeframe(),
        "=>",
        round(end - start, 4),
        "seconds parallel, assets:",
        len(feed.assets()),
    )


def main() raises:
    csv_sequential()
    csv_parallel()
