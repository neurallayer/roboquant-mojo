from .time import Timestamp
from .util import SmallString4
from .common import Float, float_from_string
from std.os import abort, stat, mkdir
from std.os.path import exists, expanduser, join
from std.memory import ArcPointer
from std.python import Python, PythonObject
from std.logger import Logger

comptime logger = Logger()


struct Currency(Equatable, Hashable, Writable, TrivialRegisterPassable):
    """
    Currency represents a specific currency used in financial transactions.
    """

    comptime USD = Self("USD")
    comptime EUR = Self("EUR")
    comptime GBP = Self("GBP")
    comptime JPY = Self("JPY")
    comptime USDT = Self("USDT")
    comptime USDC = Self("USDC")

    var __code: SmallString4

    @implicit
    def __init__(out self, code: String):
        self.__code = SmallString4(code)

    # Reconstruct and write the string representation instead of the raw integer
    def write_to(self, mut writer: Some[Writer]):
        self.__code.write_to(writer)

    def __rmatmul__(self, other: Float) -> Amount:
        """Allow the use of the @ operator to create an Amount with the specified currency and value.

        Args:
            other: The monetary value to be associated with the currency.

        Returns:
            An Amount instance representing the specified value in the given currency.

        Example:
        ```mojo
        usd_amount = 100.0@USD  # Creates an Amount of 100 USD
        ```
        """
        return Amount(self, other)


trait CurrencyConverter(Deinitable & Movable):
    """A CurrencyConverter is responsible for converting monetary amounts between different currencies
    based on historical exchange rates.
    """

    def convert(
        self, amount: Amount, to_currency: Currency, time: Timestamp
    ) raises -> Float:
        """Convert the monetary amount into another currency at the provided time.
        """
        ...


@fieldwise_init
struct NoConverter(CurrencyConverter):
    """Doesn't convert between different currencies."""

    def convert(
        self, amount: Amount, to_currency: Currency, time: Timestamp
    ) raises -> Float:
        if amount.currency == to_currency:
            return amount.value
        if amount.value == 0:
            return 0.0

        raise ("No conversion possible")


@fieldwise_init
struct ExchangeRate(TrivialRegisterPassable, Comparable):
    var time: Timestamp
    var rate: Float

    def __lt__(self, other: ExchangeRate) -> Bool:
        return self.time < other.time

    def __gt__(self, other: ExchangeRate) -> Bool:
        return self.time > other.time


struct Converter(CurrencyConverter, ImplicitlyCopyable):
    """
    A Converter is responsible for converting monetary amounts between different currencies
    based on historical exchange rates. It maintains a dictionary of exchange rates for different currencies
    and provides methods to convert amounts at specific timestamps.

    It assumes all the rates can be mapped to a single currency.
    """

    var _rates: ArcPointer[Dict[Currency, List[ExchangeRate]]]

    def __init__(out self, var rates: Dict[Currency, List[ExchangeRate]]):
        self._rates = ArcPointer(rates^)

    def __init__(out self):
        self._rates = ArcPointer(Dict[Currency, List[ExchangeRate]]())

    @staticmethod
    def __bisect_left(arr: List[ExchangeRate], x: Timestamp) -> Int:
        """Standard bisect-left on a list sorted ascending by `time`:
        return the first index `i` such that `arr[i].time >= x`
        (the insertion point that keeps `arr` sorted).
        Returns `0` for an empty list and `len(arr)` if every element precedes `x`.
        """
        var lo = 0
        var hi = len(arr)
        while lo < hi:
            var mid = lo + (hi - lo) // 2
            if arr[mid].time < x:
                lo = mid + 1
            else:
                hi = mid
        return lo

    @staticmethod
    def __bisect_right(arr: List[ExchangeRate], x: Timestamp) -> Int:
        """Standard bisect-right on a list sorted ascending by `time`:
        return the first index `i` such that `arr[i].time > x`
        (the insertion point after any entries exactly at `x`).
        `__bisect_right(arr, x) - 1` is the index of the last element with
        `time <= x`. Returns `0` for an empty list.
        """
        var lo = 0
        var hi = len(arr)
        while lo < hi:
            var mid = lo + (hi - lo) // 2
            if arr[mid].time <= x:
                lo = mid + 1
            else:
                hi = mid
        return lo

    def __init__(out self, *, copy: Self):
        self._rates = copy._rates.copy()

    def _get_rate(self, currency: Currency, time: Timestamp) raises -> Float:
        ref rates = self._rates[][currency]
        if len(rates) == 0:
            raise Error("no exchange rates available for currency")
        # `rates` must be sorted ascending by `time`. `__bisect_left` returns
        # the first index with `time >= query`; clamp to the last valid entry.
        var idx = Self.__bisect_left(rates, time)
        idx = min(idx, len(rates) - 1)
        return rates[idx].rate

    def convert(
        self, amount: Amount, to_currency: Currency, time: Timestamp
    ) raises -> Float:
        """Convert the monetary amount into another currency at the provided time.
        """
        if amount.currency == to_currency:
            return amount.value
        var value = (
            amount.value
            * self._get_rate(to_currency, time)
            / self._get_rate(amount.currency, time)
        )
        return value


def __download_ecb_exchange_rates() -> Bool:
    var python_code = """
import io
import urllib.request
import zipfile
from pathlib import Path

url = "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist.zip"
with urllib.request.urlopen(url, timeout=10) as response:
    content = response.read()
with zipfile.ZipFile(io.BytesIO(content)) as z:
    p = Path.home() / ".roboquant"
    z.extractall(p)
    """
    var success = Python().eval(code=python_code)
    return success


def load_ecb_exchange_rates() raises -> Converter:
    """Load the ECB exchange rates from the local file system or download them if not present.

    Returns:
        A Converter instance containing the loaded exchange rates.
    """

    var roboquant_home = expanduser("~/.roboquant")
    if not exists(roboquant_home):
        logger.info("Creating roboquant home at ~/.roboquant")
        mkdir(roboquant_home)

    var filename = join(roboquant_home, "eurofxref-hist.csv")
    var today = Timestamp.now()
    if not exists(filename) or not today.same_day(
        Timestamp(stat(filename).st_birthtimespec.as_nanoseconds())
    ):
        if not __download_ecb_exchange_rates():
            logger.warning(
                "failed downloading new ECB rates, trying to process anyway."
            )

    var file = open(filename, "r")
    var lines = file.read().split("\n")
    var codes = lines[0].strip().removesuffix(",").split(",")[1:]
    var currencies = [Currency(String(code)) for code in codes]
    logger.debug(currencies)

    var rates = [List[ExchangeRate]() for _ in currencies]
    var l = len(codes)
    for line in lines[1:]:
        var row = line.strip().split(",")
        if len(row) <= l:
            continue
        var dt = row[0]
        var time = Timestamp.from_iso(String(dt))
        for idx in range(l):
            var col = row[idx + 1]
            if col == "N/A":
                continue
            try:
                var rate = float_from_string(col)
                var exchange_rate = ExchangeRate(time, rate)
                rates[idx].append(exchange_rate)
            except:
                logger.warning("Could not parse rate: ", col)

    var all_rates = Dict[Currency, List[ExchangeRate]](capacity=l + 1)
    while len(rates) > 0:
        var exchange_rates = rates.pop()
        sort(exchange_rates)
        all_rates[currencies.pop()] = exchange_rates^
    all_rates[Currency.EUR] = [ExchangeRate(Timestamp.MIN, 1.0)]
    return Converter(all_rates^)


@fieldwise_init
struct Amount(Equatable, ImplicitlyCopyable, Roundable, Writable, Absable, TrivialRegisterPassable, Boolable):
    """Holds the monetary value of a single currency."""

    var currency: Currency
    var value: Float

    @staticmethod
    def zero(currency: Currency) -> Self:
        """Create a zero amount for the provided currency."""
        return Self(currency, Float(0.0))

    def __bool__(self) -> Bool:
        """Return true if the amount is not zero, false otherwise."""
        return self.value != 0.0

    def __round__(self) -> Amount:
        return Self(self.currency, round(self.value))

    def __round__(self, number: Int) -> Amount:
        return Self(self.currency, round(self.value, number))

    def write_to(self, mut writer: Some[Writer]):
        writer.write(self.value, "@", self.currency)

    def __add__(self, other: Amount) -> Wallet:
        return Wallet(self, other)

    def abs(self, value: Amount) -> Amount:
        return Amount(self.currency, abs(self.value))

    def __mul__(self, other: Float) -> Amount:
        return Amount(self.currency, self.value * other)

    def __lt__(self, other: Float) -> Bool:
        return self.value < other

    def __le__(self, other: Float) -> Bool:
        return self.value <= other

    def __gt__(self, other: Float) -> Bool:
        return self.value > other

    def __ge__(self, other: Float) -> Bool:
        return self.value >= other

    def __neg__(self) -> Self:
        return Amount(self.currency, -self.value)

    def __abs__(self) -> Self:
        return Amount(self.currency, abs(self.value))

    def convert_to(
        self,
        currency: Currency,
        time: Timestamp,
        converter: Some[CurrencyConverter],
    ) raises -> Amount:
        """Convert this amount into another amount."""
        if self.currency == currency:
            return self.copy()
        if self.value == 0:
            return Amount(currency, 0.0)
        return Amount(currency, converter.convert(self, currency, time))


struct Wallet(Copyable, Defaultable, Sized, Writable):
    """Contains values of multiple currencies at the same time.
    This is a mutable struct.
    """

    var __balances: Dict[Currency, Float]

    def __init__(out self):
        self.__balances = {}

    def __init__(out self, *amounts: Amount):
        self.__balances = {}
        for amount in amounts:
            self._add(amount.currency, amount.value)

    @inline(.always)
    def _add(mut self, currency: Currency, delta: Float):
        """Add a delta to the balance of a specific currency in the wallet.
        If the currency is not present in the wallet, it will be added with the delta value.
        If the resulting balance for the currency becomes zero, it will be removed from the wallet.
        """
        ref value = self.__balances.setdefault(currency, Float(0.0))
        value += delta
        if value == 0.0:
            _ = self.__balances.pop(currency, 0.0)


    def deposit(mut self, amount: Amount):
        """Deposit an amount into the wallet."""
        self._add(amount.currency, amount.value)

    def deposit(mut self, wallet: Wallet):
        """Deposit a wallet into this wallet."""
        for item in wallet.__balances.items():
            self._add(item.key, item.value)

    def is_single_currency(self, currency: Currency) -> Bool:
        """Check if the wallet only contains the provided currency (or is empty).
        """
        return (len(self.__balances) == 0) or (
            (len(self.__balances) == 1) and (currency in self.__balances)
        )

    def withdraw(mut self, wallet: Wallet):
        """Withdraw a wallet from this wallet."""
        for item in wallet.__balances.items():
            self._add(item.key, -item.value)

    def withdraw(mut self, amount: Amount):
        """Withdraw an amount from the wallet."""
        self._add(amount.currency, -amount.value)

    def __sub__(self, wallet: Wallet) -> Wallet:
        var result = self.copy()
        result.withdraw(wallet)
        return result^

    def __isub__(mut self, wallet: Wallet):
        self.withdraw(wallet)

    def __isub__(mut self, amount: Amount):
        self.withdraw(amount)

    def __iadd__(mut self, wallet: Wallet):
        self.deposit(wallet)

    def __iadd__(mut self, amount: Amount):
        self.deposit(amount)

    def __add__(self, wallet: Wallet) -> Wallet:
        var result = self.copy()
        result.deposit(wallet)
        return result^

    def __sub__(self, amount: Amount) -> Wallet:
        var result = self.copy()
        result.withdraw(amount)
        return result^

    def __add__(self, amount: Amount) -> Wallet:
        var result = self.copy()
        result.deposit(amount)
        return result^

    def __contains__(self, currency: Currency) -> Bool:
        return self.__balances.__contains__(currency)

    def convert_to(
        self,
        currency: Currency,
        time: Timestamp,
        converter: Some[CurrencyConverter],
    ) raises -> Amount:
        """Convert this wallet into a single amount of the provided currency."""

        if len(self) == 0:
            return Amount(currency, 0.0)

        if len(self) == 1:
            try: return Amount(currency, self.__balances[currency]) except: pass
  
        # Multi-currency path
        var sum = Float(0)
        for item in self.__balances.items():
            sum += converter.convert(
                Amount(item.key, item.value), currency, time
            )
        return Amount(currency, sum)


    def amounts(self) -> List[Amount]:
        """Return a list of all amounts in the wallet."""
        return [Amount(item.key, item.value) for item in self.__balances.items()]

    def write_to(self, mut writer: Some[Writer]):
        for item in self.__balances.items():
            writer.write(Amount(item.key, item.value), " ")

    @inline(.always)
    def __getitem__(self, currency: Currency) -> Amount:
        """
        Get the amount for a specific currency.
        If the currency is not present, a zero amount is returned.
        """
        return Amount(currency, self.__balances.get(currency, Float(0.0)))

    def __len__(self) -> Int:
        return len(self.__balances)
