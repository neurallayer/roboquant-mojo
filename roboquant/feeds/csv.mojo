from roboquant.feeds.historic_feed import HistoricFeed
from roboquant.feed import PriceItem, Event, Candle
from roboquant.money import Currency
from roboquant.time import Timestamp, UTCDateTime
from roboquant.asset import Asset, Symbol
from std.os import listdir
from std.utils import Variant, BlockingScopedLock, BlockingSpinLock
from max.algorithm import parallelize
from std.logger import Logger


comptime logger = Logger()

from std.pathlib import Path
from std.os import listdir


def _listdir(path: Path) raises -> List[Path]:
    # Temp workaround for a bug in Mojo stdlib
    var ls  = listdir(path)
    return List[Path](length=len(ls), fill_with=lambda i: path / ls[i])

def _find_files_recursive(var path: Path, extension: String) raises -> List[Path]:
    """Recursively find all files with the given extension."""
    var result = List[Path]()
    for entry in _listdir(path):
        if entry.is_dir():
            # Recurse into subdirectory
            result += _find_files_recursive(entry, extension)
        elif entry.is_file() and (extension == "" or entry.suffix() == extension):
            result.append(entry)
    
    return result^

def csv_feed(
    dir_path: String,
    extension: String = "",
    currency: Currency = Currency.USD,
) raises -> HistoricFeed:
    """Parse the CSV files in a directory and return a HistoricFeed.

    The CSV files are expected to be in the Stooq format. The filename is used
    detemine the symbol name of the stock.
    The extension is used to filter the files. The currency is used for the assets.
    """

    var data = Dict[Timestamp, List[PriceItem]]()
    var all_entries = _find_files_recursive(dir_path, extension)

    for entry in all_entries:
        var prices = __parse_stooq_file(entry.__fspath__(), currency)
        for time, item in prices:
            if time in data:
                data[time].append(item.copy())
            else:
                data[time] = [item.copy()]
    var events = [Event(elem.key, elem.value.copy()) for elem in data.items()]
    sort(events)
    return HistoricFeed(events^)


@fieldwise_init
struct CSVResult(Copyable):
    var prices: List[Tuple[Timestamp, PriceItem]]


def csv_feed_parallel(
    dir_path: String,
    extension: String = ".csv",
    currency: Currency = Currency.USD,
    num_workers: Optional[Int] = None 
) raises -> HistoricFeed:
    """Parse the CSV files in parallel."""

    var data = Dict[Timestamp, List[PriceItem]]()
    var all_entries = _find_files_recursive(dir_path, extension)

    var all_result = List[CSVResult](capacity=len(all_entries))
    var lock = BlockingSpinLock()

    def __parse(idx: Int) {all_entries, currency, mut all_result, mut lock}:
        var path = all_entries[idx]
        var result = __parse_stooq_file(path, currency)

        with BlockingScopedLock(lock):
            all_result.append(CSVResult(result^))

    # parse all files and wait for all to be done.
    var workers = num_workers.value() if num_workers else min(len(all_entries), 16)
    parallelize(__parse, len(all_entries), workers)

    for result in all_result:
        for time, price_item in result.prices:
            if time in data:
                data[time].append(price_item.copy())
            else:
                data[time] = [price_item.copy()]

    var events = [Event(elem.key, elem.value.copy()) for elem in data.items()]
    sort(events)
    return HistoricFeed(events^)


def __parse_stooq_file(path: Path, currency: Currency) -> List[Tuple[Timestamp, PriceItem]]:
    """Parse a Stooq CSV file and return a list of (Timestamp, PriceItem) tuples.
    You can download the daily US stock files from https://stooq.com/db/h/.
    """
    var filename = path.path
    var result = List[Tuple[Timestamp, PriceItem]]()
    var symbol = filename.split(".")[0].upper()
    var asset = Asset.Stock(symbol, currency)
    try:
        var file = open(filename, "r")
        var lines = file.read().split("\n")[1:]
        for line in lines:
            var row = line.strip().split(",")
            if len(row) < 9:
                continue
            try:
                var candle = Candle(row[4], row[5], row[6], row[7], row[8])
                var date = row[2]
                var dt = UTCDateTime(
                    year=Int(date[codepoint=0:4]),
                    month=Int(date[codepoint=4:6]),
                    day=Int(date[codepoint=6:8]),
                    hour=21,  # 9PM closing time in UTC (skipping dst)
                )
                var ts = dt.timestamp()
                result.append((ts, PriceItem(asset, candle^)))
            except e:
                logger.warning("error while parsing line: ", String(e))
    except e:
        logger.warning("error while opening file: ", String(e))
    return result^
