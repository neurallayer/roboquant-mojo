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


def csv_feed(
    dir_path: String,
    extension: String = ".csv",
    currency: Currency = Currency.USD,
) raises -> HistoricFeed:
    """Parse the CSV files in a directory and return a HistoricFeed.

    The CSV files are expected to be in the Stooq format. The filename is used as the symbol.
    The extension is used to filter the files. The currency is used for the assets.
    """

    var data = Dict[Timestamp, Dict[Asset, PriceItem]]()
    var all_entries = listdir(dir_path)

    for entry in all_entries:
        if entry.endswith(extension):
            var symbol = entry.split(".")[0].upper()
            var asset = Asset.Stock(symbol, currency)
            var prices = __parse_stooq_file(dir_path + "/" + entry)
            for ts, item in prices:
                if ts in data:
                    data[ts][asset] = item.copy()
                else:
                    data[ts] = {asset: item.copy()}

    var events = [Event(elem.key, elem.value.copy()) for elem in data.items()]
    sort(events)
    return HistoricFeed(events^)


@fieldwise_init
struct CSVResult(Copyable):
    var filename: String
    var symbol: Symbol
    var prices: List[Tuple[Timestamp, PriceItem]]


def csv_feed_parallel(
    dir_path: String,
    extension: String = ".csv",
    currency: Currency = Currency.USD,
    num_workers: Optional[Int] = None 
) raises -> HistoricFeed:
    """Parse the CSV files in parallel."""

    var data = Dict[Timestamp, Dict[Asset, PriceItem]]()
    var file_entries = listdir(dir_path)
    var entries = [
        entry
        for entry in file_entries
        if entry.endswith(extension)
    ]
    var all_entries = [dir_path + "/" + entry for entry in entries]
    var all_result = List[CSVResult](capacity=len(all_entries))
    var lock = BlockingSpinLock()

    def __parse(idx: Int) {all_entries, entries, mut all_result, mut lock}:
        var filename = all_entries[idx]
        var result = __parse_stooq_file(filename)
        # Use the bare file name (`entries[idx]`) for the symbol, not the path.
        var symbol = entries[idx].split(".")[0].upper()

        with BlockingScopedLock(lock):
            all_result.append(CSVResult(filename, symbol, result^))

    # parse all files and wait for all to be done.
    var workers = num_workers.value() if num_workers else min(len(all_entries), 64)
    parallelize(__parse, len(all_entries), workers)

    for result in all_result:
        var asset = Asset.Stock(result.symbol, currency)
        for time, price_item in result.prices:
            if time in data:
                data[time][asset] = price_item.copy()
            else:
                data[time] = {asset: price_item.copy()}

    var events = [Event(elem.key, elem.value.copy()) for elem in data.items()]
    sort(events)
    return HistoricFeed(events^)


def __parse_stooq_file(filename: String) -> List[Tuple[Timestamp, PriceItem]]:
    """Parse a Stooq CSV file and return a list of (Timestamp, PriceItem) tuples.
    You can download the daily US stock files from https://stooq.com/db/h/.
    """
    var result = List[Tuple[Timestamp, PriceItem]]()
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
                result.append((ts, PriceItem(candle^)))
            except e:
                logger.warning("error while parsing line: ", String(e))
    except e:
        logger.warning("error while opening file: ", String(e))
    return result^
