# roboquant_mojo

A [Mojo](https://www.modular.com/mojo) port of [roboquant](https://github.com/roboquant/roboquant):
an event-driven backtesting and algo-trading engine.

It is designed to be a **framework** rather than a **ready-to-trade system**: it provides the plumbing for an end-to-end backtest or walk-forward simulation, but you still need to implement your own strategy and broker adapters.

Right now it is in an early, proof-of-concept stage (version `0.2.0`), with only a
synthetic random-walk feed, a simple Stooq-format CSV feed and a simulated broker.
The goal is to have a fully functional end-to-end flow that can be extended with real data and brokers.

The engine replays a stream of price events through a small number of
interchangeable components — a **feed**, a **strategy**, a **trader**,
a **broker** and a **journal**.

```mermaid
flowchart LR
    F[Feed] -->|Event| S[Strategy]
    S -->|"List[Signal]"| T[Trader]
    T -->|"List[Order]"| B[Broker]
    B -->|"Account"| J[Journal]
```

---

## Contents

- [roboquant\_mojo](#roboquant_mojo)
  - [Contents](#contents)
  - [Install \& run](#install--run)
    - [Pixi tasks](#pixi-tasks)
  - [Quick start](#quick-start)
  - [Architecture](#architecture)
  - [Data flow](#data-flow)
  - [Testing](#testing)

---

## Install & run

```bash
# Install (or refresh) the pixi environment
pixi install

# Run the bundled tests
pixi run test
```

Requirements: [pixi](https://pixi.sh), on `osx-arm64` or `linux-64`. The
environment provides Mojo `>=1.2.0`, the `decimo` (`Decimal128`) and `max`
packages, Python 3.14, and `matplotlib`/`numpy` for plotting. Platforms,
dependencies and tasks are declared in `pixi.toml`.

The modules inside `roboquant/` use relative imports (`from .feed import ...`)
and are imported as a package (`from roboquant.feed import ...`). The pixi
tasks first **precompile** them into `lib/roboquant.mojoc`
(`pixi run precompile`, `mojo precompile -I lib roboquant/ -o lib/roboquant.mojoc`)
and then run with `-I lib` on the module path.

### Pixi tasks

| Task                   | What it does                                                                                          |
| ---------------------- | ----------------------------------------------------------------------------------------------------- |
| `pixi run precompile`  | Precompile `roboquant/` to `lib/roboquant.mojoc`.                                                     |
| `pixi run test`        | `tests/run_tests.sh`: run every `tests/test_*.mojo` / `tests/*_test.mojo` file (precompiles first).   |
| `pixi run demo`        | `tests/demo_chart.mojo`: random-walk backtest + matplotlib charts (precompiles first).                |
| `pixi run perf`        | `tests/test_run.mojo`: ~26 years of 10-minute bars; full-history + walk-forward `split(4)` runs with `measured_run` timings (precompiles first). |
| `pixi run perf2`       | `tests/test_csv.mojo`: CSV loading benchmark; skips if no local Stooq data is present (precompiles first). |
| `pixi run profile`     | Same as `perf`, but compiled with debug info for profiling.                                           |

The `demo` task opens matplotlib windows; `perf` prints per-run equity and
per-stage timings (`broker.sync`, `strategy.create_signals`,
`trader.create_orders`, `broker.place_orders`, `journal.track`).

## Quick start

A minimal end-to-end backtest wires the stock implementations together:

```mojo
from roboquant.feed import random_walk
from roboquant.strategy import EMACrossOver
from roboquant.trader import FlexTrader
from roboquant.broker import SimBroker
from roboquant.journal import EquityTracker
from roboquant.time import Duration
from roboquant.run import run

def main() raises:
    # 1-hour bars over one year for 8 synthetic tickers
    var feed = random_walk(
        start="2025-01-01", end="2026-01-01", step=Duration(hours=1), n_assets=8
    )

    var strategy = EMACrossOver()   # strategy
    var trader = FlexTrader()       # trader
    var broker = SimBroker()        # broker (starts with 100k USD)
    var journal = EquityTracker()   # journal

    run(feed, strategy, trader, broker, journal)

    print("performance:", journal.get_performance() * 100.0, "%")
```

Compile and run it against the precompiled package, e.g.:

```bash
pixi run mojo -I lib my_backtest.mojo
```

Every component is a `trait`, so you only need to implement the relevant
methods to plug in your own version — for example a `Strategy` that returns
`Signal`s, a `Trader` that sizes orders, a `Broker` that talks to a real
exchange, or a `Journal` that persists results. `run()` itself does not return
anything; read results back from the journal (or inspect `broker`).

## Architecture

The design is built around traits, one per responsibility:

| Trait               | File                      | Responsibility                                             |
| ------------------- | ------------------------- | ---------------------------------------------------------- |
| `Strategy`          | `roboquant/strategy.mojo` | Turn an `Event` into a list of `Signal`s                   |
| `Trader`            | `roboquant/trader.mojo`   | Turn `Signal`s + `Account` into a list of `Order`s         |
| `Broker`            | `roboquant/broker.mojo`   | Execute orders and report the updated `Account`            |
| `Journal`           | `roboquant/journal.mojo`  | Observe (and optionally persist) what happened             |
| `CurrencyConverter` | `roboquant/money.mojo`    | Convert `Amount`s / `Wallet`s between currencies over time |

`PricingStrategy` and `CandleStrategy` are convenience sub-traits of
`Strategy`. Not traits: `PriceItem` is a `Variant[Candle, Quote, TradePrice]`
wrapper, and `HistoricFeed` is the concrete feed type. There is no separate
`Feed` trait; `run()` takes a `HistoricFeed`.

`run()` (`roboquant/run.mojo`) is the only place that knows about all of them,
keeping the components independent and easy to swap. `measured_run()` is the
same loop with per-stage timing.

## Data flow

For every event in the feed, `run()` performs one iteration:

```mermaid
sequenceDiagram
    participant R as run()
    participant F as Feed
    participant B as Broker
    participant S as Strategy
    participant T as Trader
    participant J as Journal

    R->>F: next Event
    R->>B: sync(evt) → Account
    R->>S: create_signals(evt)
    S-->>R: List[Signal]
    R->>T: create_orders(signals, account, evt)
    T-->>R: List[Order]
    R->>B: place_orders(orders)
    R->>J: track(account, evt, signals, orders)
```

Notes:

- The broker is synced **before** the strategy runs, so the strategy and trader
  always see the freshest account state.
- Orders are placed but filled on the **next** `sync()` call, which mirrors how
  real brokers behave. The `account` passed to `journal.track(...)` is the
  snapshot returned by `sync()` *before* this step's orders are placed; the
  orders are passed separately.
- If a `Timeframe` is supplied, events before it are skipped, events outside it
  are not processed, and iteration stops once `evt.time > timeframe`, i.e.
  `evt.time >= timeframe.end` for a half-open timeframe or
  `evt.time > timeframe.end` when `inclusive` (containment honors
  `timeframe.inclusive`).



## Testing

There **is** a test runner. `pixi run test` precompiles the package and runs
`tests/run_tests.sh`, which executes every `tests/test_*.mojo` /
`tests/*_test.mojo` file as a separate `mojo` program, reporting per-file
pass/fail. 

Tests use `std.testing.TestSuite` with `assert_*` and
`TestSuite.discover_tests[__functions_in_module()]().run()`.

```bash
pixi run test
```
