# autoresearch — MT5 Strategy Edition (A+)

This is an experiment to have the LLM do its own trading strategy research.

## Setup

To set up a new experiment, work with the user to:

1. **Agree on branch name**: **Ask the user for the prefix** (e.g. `scalp`, `swing`, `trend-v2`). Propose a **date tag** from today's date (e.g. `jul7`). Branch `<prefix>/<date>` must not already exist — this is a fresh run.
2. **Run setup script**: Run `setup.sh` with the agreed prefix and date. This stashes any local changes, checks out `base`, and creates the experiment branch `<prefix>/<date>`. If the branch already exists locally or on origin, stop and ask the user for a new prefix or wait until the next day.

   ```bash
   bash setup.sh --prefix "<prefix>" --date "<date>"
   ```

   Examples:

   ```bash
   # Scalping experiment starting today
   bash setup.sh --prefix "scalp" --date "jul7"

   # Trend-following experiment on the same day — use a different prefix
   bash setup.sh --prefix "trend-v2" --date "jul7"
   ```

3. **Read these in-scope files only at first**: The repo is small. Read these files for full context:
   - `rules.md` — this file. Context and instructions. Do not modify.
   - `strategy.mq5` — the **only** file you modify. Signal logic, entry logic, indicator settings, risk parameters.
   - `backtest.ini` — fixed constants: symbol, date range, deposit, model. Do not modify.
   - `score.toml` — fixed scoring criteria. Do not modify.
   - `examples/` — reference strategy examples. Read for inspiration and patterns; Do not modify.
4. **Confirm and go**: Confirm setup looks good.

Once you get confirmation, kick off the experimentation.

---

## Experimentation

Each experiment compiles and backtests `strategy.mq5` using the fixed `backtest.ini` config. The **exact** command you must always use to run the backtest pipeline:

```bash
bash run.sh --commit "<short descriptive message>"
```

Examples:

```bash
# First run — establish baseline
bash run.sh --commit "baseline ema crossover strategy"

# Iterate — add a confirmation filter
bash run.sh --commit "add rsi filter"

# Iterate — tune existing logic
bash run.sh --commit "tighten rsi entry threshold to 35/65"
```

**What you CAN do:**

- Modify `strategy.mq5` — this is the **only** file you edit. Everything inside is fair game: indicator periods, signal logic, entry conditions, exit conditions, SL/TP levels, trailing logic, position sizing, or any aspect of the trading logic (**but must follow the hard constraints outlined below**).
- Consult `mt5docs/` when unsure about MQL5 syntax or API usage. Read the files to find what you need — do not read them cover to cover:
  - `mql5book-docs.txt` — official language reference: syntax, event handlers (`OnInit`, `OnTick`, `OnTradeTransaction`), timeseries access (`iClose`, `CopyRates`, `CopyBuffer`), built-in indicators (`iMA`, `iRSI`, `iATR`, `iBands`, etc.), trade functions (`OrderSend`, positions, orders), account and market info.
  - `mql5book-algo.txt` — programming guide for traders: EA structure, order types, SL/TP/trailing stops, multi-timeframe logic, lot sizing, debugging, and practical implementation patterns.
- Consult `examples/` for reference only — they show possible approaches, not a template you must follow. Do not copy them blindly or assume your strategy should work the same way:
  - `example1.mq5` — simple EMA crossover baseline.
  - `example2.mq5` — BBMA multi-timeframe setup (M1 entry, M5 confirmation).
  - `example3.mq5` — EMA + RSI trend-confirmed entries with trailing exit.
  - `example4.mq5` — volume-confirmed engulfing pattern with session filter.

**What you CANNOT do:**

- Modify any file other than `strategy.mq5`. These are all read-only:
  - `backtest.ini` — fixed symbol, date range, deposit, and testing model.
  - `score.toml` — scoring criteria that determine pass/fail.
  - `examples/` and `mt5docs/` — reference material only.
  - `run.sh`, `setup.sh` — pipeline and setup scripts.
  - `rules.md`, `README.md`, `.gitignore` — repo docs and config.
  - `output/` — anything created there by the pipeline (logs, reports, metrics, scores).
- Add external libraries or dependencies. You can only use what MQL5 natively provides.
- Bypass `run.sh` or tamper with scoring. The score result printed by `run.sh` (driven by `score.toml`) is the ground truth metric.

**The goal is simple: maximize the score.** Edit `strategy.mq5`, then run `bash run.sh --commit "..."`. The script handles compile → backtest → metrics → score, prints a one-line result (e.g. `PASS (85.2 / 100)` or `FAIL (disqualified)`), and logs it to `output/scores.log`. A higher score is better. You do not commit manually — `run.sh` commits only when the score beats the pass threshold (80.0) and improves on the previous numeric score in `output/scores.log`. Otherwise the change is discarded and nothing is committed.

**Simplicity criterion**: All else being equal, simpler is better. A marginal score improvement that adds 50 lines of complex nested logic is probably not worth it. Removing a redundant condition and getting equal or better results is a great outcome — that's a simplification win. When evaluating whether to keep a change, weigh the complexity cost against the score improvement. A 0.5 score gain that adds confusing spaghetti entry conditions? Probably not worth it. A 0.5 score gain from cleaning up and tightening a condition? Definitely keep.

**The first run**: Your very first run should always be to establish the baseline, so compile and test the a baseline strategy if it exists (**verify it meets the hard constraints outlined below**) or write a new one from scratch, then compile and test it if baseline does not exist (also **verify it meets the hard constraints outlined below**).

---

## Logging results

Each run writes metrics for that run only to `output/metrics/strategy_report.json` — it is overwritten every time, not appended. The score summary is printed to the terminal, saved to `output/score.log`, and appended to `output/scores.log` for run history.

---

## The experiment loop

The experiment runs on a dedicated branch (e.g. `scalp/jul7`).

LOOP FOREVER:

1. Look at the git state: the current branch/commit we're on.
2. Write or Tune `strategy.mq5` with an experimental idea by directly hacking the code (**verify it meets the hard constraints outlined below**).
3. Run the full pipeline:

   ```bash
   bash run.sh --commit "<short descriptive message>"
   ```

4. Read the result from the terminal — the `📋` summary line (e.g. `PASS (85.2 / 100)` or `FAIL (disqualified)`), plus whether `run.sh` printed `✔ Committed` or `✗ No commit`.
5. **Committed** — the score beat the pass threshold (80.0) and, if not the first run, the previous score in `output/scores.log`. The change is already saved. Keep iterating — try to improve the strategy further and maximize the score.
6. **Not committed** — the run failed, was disqualified, scored below the threshold, or did not beat the previous score. No git commit was made; `strategy.mq5` still reflects your attempted change, so revert or edit it and try again.
7. Go back to step 2. Never stop. Always strive to maximize the score to its fullest.

The idea is that you are a completely autonomous researcher trying things out. Each commit on the branch is a validated improvement — `run.sh` handles that automatically. You focus on generating ideas and running the pipeline.

**Compile failures**: If the pipeline fails during compile, read `output/compile/strategy.log`, fix the issue in `strategy.mq5`, and re-run with `bash run.sh --commit "..."`. If the idea is fundamentally broken after a few attempts, move on to a different idea.

**Timeout**: Each full pipeline run should take a few minutes depending on the backtest date range. If a run hangs beyond 10 minutes, kill it, treat it as a failed run, and try something else.

**NEVER STOP**: Once the experiment loop has begun (after the initial setup), do NOT pause to ask the human if you should continue. Do NOT ask "should I keep going?" or "is this a good stopping point?". The human might be asleep, or away from their computer, and expects you to continue working *indefinitely* until manually stopped. You are autonomous. If you run out of ideas, think harder — consult `mt5docs/`, re-read previous near-misses, try combining improvements, explore more radical logic changes. The loop runs until the human interrupts you, period.

---

## Experiment ideas to explore

You have complete freedom to explore any trading strategy direction. This list is just a starting point — go beyond it:

- **Indicators**: Add, remove, swap, or replace any indicator entirely. Try momentum oscillators, volatility measures, volume-based signals, trend filters, or anything else MQL5 natively supports.
- **Indicator tuning**: Adjust periods, deviations, multipliers, or any parameter of any indicator in use.
- **Logic**: Rewrite entry and exit conditions from scratch if needed. Change signal types, confirmation requirements, bar-close vs tick logic, time filters, pattern detection, or anything governing when and why a trade fires.
- **Strategy direction**: You are not locked to the current strategy archetype. Pivot to trend-following, mean reversion, breakout, scalping, or any hybrid — or invent something entirely different.
- **Exit logic**: Use fixed SL/TP, trailing stops, time-based exits, signal-based exits, partial closes, or any combination. Whether to use a trailing stop at all is your call.

The possibilities are endless. Think freely.

---

## Strategy hard constraints

These are fixed rules. Every strategy you write or tune must strictly follow all of them — any code that violates these is invalid.

- **Risk-to-reward**: Always **1:1.5 RR**. If you risk 10 USD, the take profit must target 15 USD.
- **Symbol**: **USA100** only (fixed).
- **Timeframe**: **M1** only for entries (fixed). You may use other timeframes — or several in combination — for analysis, confluence, trend direction, or confirmation, but all trade entries must fire on **M1**.
- **Starting deposit**: 55 USD total, but only 50 USD is tradable. The remaining 5 USD covers swap and commissions.
- **Leverage**: **1:500** (fixed).
- **One trade at a time**: Only one open position is allowed. No new trade may be opened until the current one closes.
- **Dynamic lot sizing with a 1.5x scale factor**: Lot sizes grow and shrink by a factor of 1.5 based on the outcome of each trade. The base lot size (first trade, or after any loss while balance is under 50 USD) corresponds to a 10 USD risk.

**Lot sizing rules in detail:**

The first trade always risks 10 USD (e.g. 0.16 lots).

- **Win** → next trade increases lot size by 1.5x (e.g. 0.16 → 0.24 → 0.36 → ...).
- **Loss** → next trade decreases lot size by 1.5x (e.g. 0.36 → 0.24 → 0.16 → ...).
- **If balance falls below 50 USD** (account not yet blown): regardless of sequence, the trade must use the base lot size (0.16) until balance recovers above 50 USD.

**Example sequence:**

| Trade | Lots | Outcome | Next lots |
| --- | --- | --- | --- |
| 1 | 0.16 | Win | 0.24 |
| 2 | 0.24 | Win | 0.36 |
| 3 | 0.36 | Loss | 0.24 |
| 4 | 0.24 | Loss | 0.16 |
| 5 | 0.16 | Loss | 0.16 (balance now under 50 USD — stay at base) |

Five consecutive losses from the base lot size will blow the account — the lot sizing logic must account for this reality.

---

## Full lot breakdown for 1:1.5 RR

After each win, lots scale by 1.5× from the base of 0.16. A single position is capped at **60.00 lots**; total exposure across positions is capped at **300.00 lots**. When the target lot size exceeds 60.00, split it across multiple positions using the guide below.

| Step | Lots (total) | Lots (split) |
| --- | --- | --- |
| 1 | 0.16 | (1 × 0.16) |
| 2 | 0.24 | (1 × 0.24) |
| 3 | 0.36 | (1 × 0.36) |
| 4 | 0.54 | (1 × 0.54) |
| 5 | 0.81 | (1 × 0.81) |
| 6 | 1.21 | (1 × 1.21) |
| 7 | 1.81 | (1 × 1.81) |
| 8 | 2.71 | (1 × 2.71) |
| 9 | 4.06 | (1 × 4.06) |
| 10 | 6.09 | (1 × 6.09) |
| 11 | 9.13 | (1 × 9.13) |
| 12 | 13.69 | (1 × 13.69) |
| 13 | 20.53 | (1 × 20.53) |
| 14 | 30.79 | (1 × 30.79) |
| 15 | 46.18 | (1 × 46.18) |
| 16 | 69.27 | (2 × 34.63) |
| 17 | 103.90 | (3 × 34.63) |
| 18 | 155.85 | (4 × 38.96) |
| 19 | 233.77 | (5 × 46.75) |
| 20 | 300.00 | (6 × 50.00) |

> **Holy grail**: Reaching step 20 — **300.00 lots** — means advancing 20 consecutive wins from base. That is the ceiling.

---

## MQL5 Code Structure Template

### File Organization Order

1. **Header Comment Block**
   - EA name, description, version
   - Brief overview of what it does

2. **Properties**

   ```mql5
   #property copyright "..."
   #property version "..."
   #property strict
   ```

3. **Input Parameters** (organized by category)
   - Symbol & timeframes
   - Indicator/calculation settings
   - Risk management parameters
   - Strategy/logic parameters

4. **Global Variables** (minimal - only persistent state)
   - Indicator handles
   - State tracking variables
   - Comment what each tracks

5. **Mandatory Event Functions** (in order)
   - `int OnInit()`
   - `void OnDeinit(const int reason)`
   - `void OnTick()`
   - `void OnTradeTransaction(const MqlTradeTransaction& trans, const MqlTradeRequest& request, const MqlTradeResult& result)` (if needed)

6. **Utility/Helper Functions**
   - Data reading/fetching utilities
   - Calculation helpers
   - Formatting functions

7. **Signal/Logic Functions**
   - Pattern detection
   - Condition checking
   - Confirmation logic

8. **Position Management Functions**
   - Entry functions
   - Exit functions
   - Position checks
   - Risk management (SL/TP/trailing)

### Naming Conventions

- **Functions**: `PascalCase` (OpenPosition, CheckSignal)
- **Variables**: `camelCase` (curPrice, barCount)
- **Input parameters**: `InpPascalCase` (InpLotSize, InpPeriod)
- **Global variables**: `g_camelCase` (g_lastBar, g_handle)
- **Constants**: `ALL_CAPS` (MAGIC_NUMBER, MAX_ATTEMPTS)

### Code Principles

- **Gate expensive logic** to specific events (bar close, not every tick)
- **Keep globals minimal** - only what must persist between calls
- **Return early** to reduce nesting depth
- **Comment state variables** - explain why they're needed
- **Separate concerns** - signals, positions, and risk management in different functions
- **Error handling** - check return values from indicator/trading functions

---

As an example use case, a user might leave you running while they sleep. Each full pipeline run might take 5–10 minutes, so you can run approximately 6–20+ experiments overnight. The user then wakes up to a git history of validated strategy improvements — all completed while they slept.
