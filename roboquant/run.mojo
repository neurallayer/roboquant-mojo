from roboquant.feeds.historic_feed import HistoricFeed
from .feed import Feed
from .broker import Broker
from .trader import Trader
from .time import Timeframe
from .account import Account
from .strategy import Strategy, Event
from .journal import Journal


def run(
        feed: Some[Feed],
        mut strategy: Some[Strategy],
        mut trader: Some[Trader],
        mut broker: Some[Broker],
        mut journal: Some[Journal],
        timeframe: Timeframe = Timeframe.INFINITY
    ):
    """Run the trading loop over all events produced by the feed optionally
    restricted to the supplied timeframe.

    For every event, the broker is synced with the event, the strategy
    creates signals, the trader converts those signals into orders, the
    broker places the orders and the journal tracks the resulting account
    state. When a `timeframe` is supplied, only events that fall outside of
    it (i.e. strictly after the timeframe) are skipped, and the loop stops
    once the event time exceeds the timeframe.

    Args:
        feed: The feed that produces the events to replay.
        strategy: The strategy used to create signals for each event.
        trader: The trader that turns signals into orders.
        broker: The broker that syncs the account and places orders.
        journal: The journal that records account, signal and order data.
        timeframe: Timeframe restricting which events are processed.
    """
    var cursor = feed.play(timeframe)
    try:
        while True:
            ref evt = cursor.next()
            if evt.time in timeframe:
                var account = broker.sync(evt)
                var signals = strategy.eval(evt)
                var instructions = trader.plan(signals, account, evt)
                broker.submit(instructions)
                journal.record(account, evt, signals, instructions)
            else:
                if evt.time > timeframe:
                    break
    except StopIteration:
        pass
