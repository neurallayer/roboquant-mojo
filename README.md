# roboquant_mojo

A [Mojo](https://www.modular.com/mojo) port of [roboquant](https://github.com/roboquant/roboquant):
an event-driven backtesting and algo-trading engine.

It is designed to be a **framework** rather than a **ready-to-trade system**: it provides the plumbing for an end-to-end backtest or walk-forward simulation, but you still need to implement your own strategy and broker adapters.

Right now it is in an early, proof-of-concept stage (version `0.3.0`), with a synthetic random-walk feed, a Stooq-format CSV feed (sequential + parallel), a simulated broker, and a currency converter with ECB exchange rate support.
The goal is to have a fully functional end-to-end flow that can be extended with real data and brokers.

The engine replays a stream of price events through a small number of
interchangeable components — a **feed**, a **strategy**, a **trader**,
a **broker** and a **journal**.

```mermaid
flowchart LR
    F[Feed] -->|Event| S[Strategy]
    S -->|"List[Signal]"| T[Trader]
    T -->|"List[Instruction]"| B[Broker]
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
environment provides Mojo `>=1.3.0`, `decimo` `>=0.17.0` (for `Decimal128` sizes),
`max` `>=26.7.0`, Python 3.14, and `matplotlib`/`numpy` for plotting.
Platforms, dependencies and tasks are declared in `pixi.toml`.

The modules inside `roboquant/` use relative imports (`from .feed import ...`)
and are imported as a package (`from roboquant.feed import ...`). The pixi
tasks first **precompile** them into `lib/roboquant.mojoc`
(`pixi run precompile`, `mojo precompile -I lib roboquant/ -o lib/roboquant.mojoc`)
and then run with `-I lib` on the module path.

### Pixi tasks

| Task                   | What it does                                                                                          |
| ---------------------- | ----------------------------------------------------------------------------------------------------- |
| `pixi run precompile`  | Precompile `roboquant/` to `lib/roboquant.mojoc`.                                                     |
| `pixi run test`        | Run all unit tests via `tests/test_all.mojo` (precompiles first).                                     |
| `pixi run basic`       | `examples/basic_run.mojo`: simple end-to-end backtest with random-walk feed (precompiles first).       |
| `pixi run chart`       | `examples/demo_chart.mojo`: random-walk backtest + matplotlib charts (precompiles first).              |
| `pixi run perf`        | `tests/test_perf.mojo`: ~26 years of hourly bars with 500 assets; full-history + walk-forward runs.    |
| `pixi run csv`         | `tests/test_csv.mojo`: CSV loading benchmark (sequential + parallel); skips if no local data.         |
| `pixi run parallel`    | Same as `perf`.                                                                                       |
| `pixi run profile`     | Profile build of `tests/test_run.mojo` with debug info.                                               |

The `chart` task opens matplotlib windows; `perf` prints per-run equity and
timings.

## Quick start

A minimal end-to-end backtest wires the stock implementations together:

```mojo
from roboquant import random_walk, FlexTrader, SimBroker, Duration, run
from roboquant.strategy import EMACrossOver
from roboquant.journal import EquityTracker

def main() raises:
    # Create a random-walk feed with daily bars from 2020-01-01 to 2026-01-01
    var feed = random_walk(start="2020-01-01", end="2026-01-01")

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
| `Trader`            | `roboquant/trader.mojo`   | Turn `Signal`s + `Account` into a list of `Instruction`s   |
| `Broker`            | `roboquant/broker.mojo`   | Execute orders and report the updated `Account`            |
| `Journal`           | `roboquant/journal.mojo`  | Observe (and optionally persist) what happened             |
| `Feed` / `FeedCursor` | `roboquant/feed.mojo`   | Produce a stream of `Event`s                               |
| `CurrencyConverter` | `roboquant/money.mojo`    | Convert `Amount`s / `Wallet`s between currencies over time |

`PricingStrategy` and `CandleStrategy` are convenience sub-traits of
`Strategy`. `HistoricFeed` is the concrete feed type (in `roboquant/feeds/`).
`PriceItem` is a `Variant[Candle, Quote, Trade]` wrapper.
`Instruction` is a `union` of `New(OrderInstruction)`, `Cancel(CancelInstruction)`
and `Modify(ModifyInstruction)`.

`run()` (`roboquant/run.mojo`) is the only place that knows about all of them,
keeping the components independent and easy to swap. It takes a `HistoricFeed`,
obtains a cursor via `feed.play(timeframe)`, and iterates events.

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

    R->>F: next
    F-->>R: Event
    R->>B: sync(evt)
    B-->>R: Account
    R->>S: eval(evt)
    S-->>R: List[Signal]
    R->>T: plan(signals, account, evt)
    T-->>R: List[Instruction]
    R->>B: submit(instructions)
    R->>J: record(account, evt, signals, instructions)
```

Notes:

- The broker is synced **before** the strategy runs, so the trader
  always sees the freshest account state.
- instructions are submitted but filled on the **next** `sync()` call, which mirrors how
  real brokers behave. The `account` passed to `journal.record(...)` is the
  snapshot returned by `sync()` *before* this step's orders are submitted; the
  orders are passed separately.
- If a `Timeframe` is supplied, events before it are skipped, events outside it
  are not processed, and iteration stops once `evt.time > timeframe`.

## Testing

Tests use `std.testing.TestSuite` with `assert_*` and
`TestSuite.discover_tests[...]().run()`. The main runner is `tests/test_all.mojo`
which discovers all unit tests in `tests/unit/`.

```bash
pixi run test
```
