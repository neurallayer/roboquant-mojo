from .account import Account, Execution
from .common import Float
from .feed import Event
from .strategy import Signal
from .instruction import Instruction
from .money import Wallet, CurrencyConverter, NoConverter
from std.time import perf_counter
from .time import Timestamp, TimeSeries, Duration, Timeframe
from std.logger import Logger

comptime logger = Logger()

trait Journal:
    """Log and/or store the progress of a run.
    """

    def record(mut self, account: Account, event: Event, signals: List[Signal], orders: List[Instruction]) -> None:
        """Record the progress of a run by logging or storing the account, event, signals, and orders.
        This method is called after each event is processed during a run.
        """
        ...

@fieldwise_init
struct NoJournal(Journal):
    """Journal that doesn't record anything."""

    def record(mut self, account: Account, event: Event, signals: List[Signal], instructions: List[Instruction]) -> None:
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

    def print_performance(self, duration: Duration = Duration(days=365)) -> None:
        """Print the equity performance of the loggen equity over the specified duration.
        
        Args:
            duration: The duration over which to calculate the performance. Default is 365 days.
        """
        var tfs = self.get_timeframe().split(duration)
        for tf in tfs:
            var start_equity = Float(0.0)
            var end_equity = Float(0.0)
            var found = False
            for idx, time in enumerate(self.times):
                if time in tf:
                    if not found:
                        start_equity = self.equity[idx]
                        found = True
                    end_equity = self.equity[idx]
            if not found:
                continue
            var perf = (end_equity / start_equity) - 1.0 if start_equity != 0.0 else 0.0
            print(tf, "=>", round(perf * 100.0, 2), "%")

    def get_timeframe(self) -> Timeframe:
        """Return the timeframe of the tracked equity."""
        if len(self.times) < 2:
            return Timeframe.empty()
        return Timeframe(self.times[0], self.times[len(self.times) - 1], inclusive=True)

    def get_performance(self) -> Float:
        """
        Calculate the performance equity percentage change from the
        start to the end of the run.
        """
        if len(self.equity) < 2:
            return 0.0
        return (self.equity[len(self.equity) - 1] / self.equity[0]) - 1.0
        
    def record(mut self, account: Account, event: Event, signals: List[Signal], instructions: List[Instruction]) -> None:
        try:
            var amt = account.equity().convert_to(account.base_currency(), event.time, self.converter)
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

    var fills: Int
    var items: Int
    var signals: Int
    var instructions: Int
    var events: Int
    var account: Optional[Account]

    def __init__(out self):
        self.fills = 0
        self.items = 0
        self.signals = 0
        self.instructions = 0
        self.events = 0
        self.account = None

    def record(mut self, account: Account, event: Event, signals: List[Signal], instructions: List[Instruction]) -> None:
        self.events += 1
        self.fills += len(account.executions)
        self.items += len(event.market_data)
        self.signals += len(signals)
        self.instructions += len(instructions)
        self.account = account.copy()


struct ProgressJournal(Journal, Writable, Defaultable):
    """Tracks the progress of a run by printing the progress to the console."""

    var signals: Int
    var events: Int
    var prices: Int
    var instructions: Int
    var start_time: Optional[Timestamp]
    var last_time: Optional[Timestamp]

    def __init__(out self):
        self.signals = 0
        self.events = 0
        self.prices = 0
        self.instructions = 0
        self.start_time = None
        self.last_time = None

    
    def record(mut self, account: Account, event: Event, signals: List[Signal], instructions: List[Instruction]) -> None:
        self.events += 1
        self.signals += len(signals)
        self.prices += len(event.market_data)
        self.instructions += len(instructions)
        if self.start_time is None:
            self.start_time = event.time
        self.last_time = event.time
  

@fieldwise_init
struct TradeTracker(Journal, Writable):
    """Tracks all the executions that are executed during a run."""

    var fills: List[Execution]

    def __init__(out self):
        self.fills = List[Execution](capacity=128)

    def record(mut self, account: Account, event: Event, signals: List[Signal], instructions: List[Instruction]) -> None:
        self.fills.extend(account.executions.copy())

    def pnl(self) -> Wallet:
        var result = Wallet()
        for trade in self.fills:
            result.deposit(trade.pnl)
        return result^

    def to_timeseries(self) -> TimeSeries:
        var times = [trade.time for trade in self.fills]
        var prices = [trade.price for trade in self.fills]
        var pnl = [trade.pnl.value for trade in self.fills]
        var data = {
            "price" : prices^,
            "pnl": pnl^
        }
        return TimeSeries(times^, data^)
