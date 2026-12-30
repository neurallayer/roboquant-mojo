from roboquant.feeds.historic_feed import HistoricFeed
from roboquant.feed import Event, PriceItem, Trade, Candle
from roboquant.money import Currency, Timestamp
from roboquant.time import Duration, Timeframe
from roboquant.common import Float
from roboquant.asset import Asset
from std.collections import Set
from std.random import random_float64, randn_float64, seed, random_ui64, shuffle

def random_walk(
    start: String,
    end: String,
    step: Duration = Duration(days=1),
    n_assets: Int = 10,
    type: String = "candle",
    currency: Currency = Currency.USD,
) raises -> HistoricFeed: 
    var tf = Timeframe(start, end, False)
    return random_walk(tf, step, n_assets, type, currency)


def random_walk(
    tf: Timeframe,
    step: Duration = Duration(days=1),
    n_assets: Int = 10,
    type: String = "candle",
    currency: Currency = Currency.USD,
) raises -> HistoricFeed:
    """
    A Random-Walk generates a sequence of `Events` with `Candle` or `Fill` price data.
    It simulates a random walk in asset prices over a specified time range and step interval.
    """

    var symbols = Set[String]()
    while len(symbols) < n_assets:
        var symbol = String()
        for _ in range(4):
            var n = random_ui64(0, 25)
            symbol += chr(Int(n) + ord("A"))
        symbols.add(symbol)

    var assets = {Asset.Stock(symbol, currency) for symbol in symbols}
    var time = tf.start
    
    var duration = tf.duration()
    var capacity = (duration // step) + 1
    var events = List[Event](capacity=capacity)

    # Select a different start price for each asset
    var prices = [Float(random_float64(50.0, 200.0)) for _ in assets]

    while True:
        var items = List[PriceItem](capacity=n_assets)
        for idx, asset in enumerate(assets):
            var price = prices[idx]
            match type:
                case "trade":
                    var trade = Trade(price, 10_000)
                    var _ = items.append(PriceItem(asset, trade^))
                case _:
                    var candle = Candle(
                        price, price * 1.01, price * 0.99, price, 10_000
                    )
                    var _ = items.append(PriceItem(asset, candle^))

            prices[idx] = price * Float(randn_float64(
                mean=1.0, standard_deviation=0.01
            ))

        events.append(Event(time, items^))
        time += step
        if time > tf:
            break

    return HistoricFeed(events^)

