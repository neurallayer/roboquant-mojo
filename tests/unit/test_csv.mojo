from std.testing import (
    assert_equal,
    assert_true,
    assert_not_equal,
    assert_almost_equal,
    TestSuite,
)

import roboquant as rq

from std.math import round
from std.os.path import expanduser, exists


def test_csv_basic() raises:  
    var dir = expanduser("~/data/daily/us/nasdaq stocks/1")
    if not exists(dir):
        print("skipping test, no data available")
        return

    var feed = rq.csv_feed(dir, extension=".txt")
    assert_equal(len(feed.assets()), 1996)


def test_csv_parallel() raises:   
    var dir = expanduser("~/data/daily/us/nasdaq stocks/1")
    if not exists(dir):
        print("skipping test, no data available")
        return

    var feed = rq.csv_feed_parallel(dir, extension=".txt")
    assert_equal(len(feed.assets()), 1996)
    

comptime cases = __functions_in_module()

