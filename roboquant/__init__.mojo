"""
Roboquant is a framework for developing and testing trading strategies in Mojo.
It provides a simple and flexible interface for backtesting, paper trading, and live trading.
The framework includes a variety of built-in strategies, as well as tools for creating custom strategies.
"""

comptime ROBOQUANT_VERSION = "0.3.0"

from .feeds.csv import csv_feed, csv_feed_parallel
from .feeds.random_walk import random_walk
from .feeds.historic_feed import HistoricFeed

from .asset import Asset
from .feed import Candle, Event, Quote, PriceItem
from .run import run
from .trader import Trader, FlexTrader
from .broker import Broker, SimBroker 

from .account import Account, Position, Size, Execution, Order
from .instruction import Instruction
from .time import Timeframe, Timestamp, Duration, UTCDateTime 

from .money import Currency, Amount, Wallet, load_ecb_exchange_rates
