from .account import Account, Trade
from .common import Float
from .feed import Event
from .strategy import Signal
from .order import Order
from .money import Wallet, CurrencyConverter, NoConverter
from std.time import perf_counter
from .time import Timestamp, TimeSeries
from std.logger import Logger

comptime logger = Logger()

trait Journal:
    """Log and/or store the progress of a run.
    """

    def track(mut self, account: Account, event: Event, signals: List[Signal], orders: List[Order]) -> None:
        """Track the progress of a run by logging or storing the account, event, signals, and orders.
        This method is called after each event is processed during a run.
        """
        ...

@fieldwise_init
struct NoJournal(Journal):
    """Journal that doesn't track anything."""

    def track(mut self, account: Account, event: Event, signals: List[Signal], orders: List[Order]) -> None:
        pass


struct EquityTracker[T: CurrencyConverter](Journal, Writable):
    """Tracks the equity of the account over time. The values are converted to
    the base currency of the account."""

    var equity: List[Float]
    var times: List[Timestamp]
    var converter: Self.T
    
    def __init__(out self, var currency_converter: Self.T = NoConverter()):
        self.equity = []
        self.times = []
        self.converter = currency_converter^

    def get_performance(self) -> Float:
        """
        Calculate the performance equity percentage change from the
        start to the end of the run.
        """
        if len(self.equity) < 2:
            return 0.0
        return (self.equity[len(self.equity) - 1] / self.equity[0]) - 1.0
        
    def track(mut self, account: Account, event: Event, signals: List[Signal], orders: List[Order]) -> None:
        try:
            var w = account.equity()
            var amt = self.converter.convert(w, account.base_currency(), event.time)
            self.equity.append(amt.value)
            self.times.append(event.time)
        except e:
            logger.warning("cannot calculate equity", e)

    def to_timeseries(self) -> TimeSeries:
        """Convert the tracked equity and times into a TimeSeries object."""
        return TimeSeries.univariate("equity", self.times.copy(), self.equity.copy())


@fieldwise_init
struct Printer(Journal, Writable, Defaultable):
    """Tracks few simple metrics like number of events, and singals.""" 

    var trades: Int
    var items: Int
    var signals: Int
    var orders: Int
    var events: Int
    var account: Optional[Account]

    def __init__(out self):
        self.trades = 0
        self.items = 0
        self.signals = 0
        self.orders = 0
        self.events = 0
        self.account = None

    def track(mut self, account: Account, event: Event, signals: List[Signal], orders: List[Order]) -> None:
        self.events += 1
        self.trades += len(account.trades)
        self.items += len(event.items)
        self.signals += len(signals)
        self.orders += len(orders)
        self.account = account.copy()


@fieldwise_init
struct TradeTracker(Journal, Writable):
    """Tracks all the trades that are executed during a run."""

    var trades: List[Trade]

    def __init__(out self):
        self.trades = List[Trade](capacity=128)

    def track(mut self, account: Account, event: Event, signals: List[Signal], orders: List[Order]) -> None:
        self.trades.extend(account.trades.copy())

    def pnl(self) -> Wallet:
        var result = Wallet()
        for trade in self.trades:
            result.deposit(trade.pnl)
        return result^

    def to_timeseries(self) -> TimeSeries:
        var times = [trade.time for trade in self.trades]
        var prices = [trade.price for trade in self.trades]
        var pnl = [trade.pnl.value for trade in self.trades]
        var data = {
            "price" : prices^,
            "pnl": pnl^
        }
        return TimeSeries(times^, data^)
