from std.testing import assert_equal, assert_true, assert_not_equal, assert_almost_equal, TestSuite, assert_false
from roboquant.broker import SimBroker
from roboquant.account import Position, Size, Amount
from roboquant.asset import Asset, Currency

def test_update_position() raises:
    var broker = SimBroker()
    var asset = Asset.Stock("AAPL", Currency.USD)
  
    # Open position
    var pnl0 = broker.__update_position(asset, Size(10), 100.0)
    assert_false(pnl0)
    assert_equal(broker.positions[asset].size, Size(10))
    assert_almost_equal(broker.positions[asset].mkt_price, 100.0)
    assert_almost_equal(broker.positions[asset].avg_price, 100.0)
    assert_equal(broker.positions[asset].mkt_value().value, 1000.0)
    assert_equal(broker.positions[asset].exposure().value, 1000.0)

     # Increase position
    var pnl1 = broker.__update_position(asset, Size(10), 110.0)
    assert_false(pnl1)
    assert_equal(broker.positions[asset].size, Size(20))
    assert_almost_equal(broker.positions[asset].avg_price, 105.0)
    assert_almost_equal(broker.positions[asset].mkt_price, 110.0)


    # Decrease position
    var pnl2 = broker.__update_position(asset, Size(-10), 120.0)
    assert_true(pnl2)
    assert_almost_equal(pnl2.value, 10.0 * (120.0 - 105.0))
    assert_equal(broker.positions[asset].size, Size(10))
    assert_almost_equal(broker.positions[asset].avg_price, 105.0)
    assert_almost_equal(broker.positions[asset].mkt_price, 120.0)

    # Close position
    var pnl3 = broker.__update_position(asset, Size(-10), 130.0)
    assert_true(pnl3)
    assert_almost_equal(pnl3.value, 10.0 * (130.0 - 105.0))
    assert_false(asset in broker.positions)


 
def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()