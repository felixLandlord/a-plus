# autoresearch — MT5 Strategy Edition (A+)

This is an experiment to have the LLM do its own trading strategy research.

## Setup

To set up a new experiment, work with the user to:

1. **Agree on branch name**: **Ask the user for the prefix** (e.g. `scalp`, `swing`, `trend-v2`). Propose a **date tag** from today's date (e.g. `jul14`). Branch `<prefix>/<date>` must not already exist — this is a fresh run.
2. **Run setup script**: Run `setup.sh` with the agreed prefix and date. This stashes any local changes, checks out `base2`, and creates the experiment branch `<prefix>/<date>`. If the branch already exists locally or on origin, stop and ask the user for a new prefix or wait until the next day.

   ```bash
   bash setup.sh --prefix "<prefix>" --date "<date>"
   ```

   Examples:

   ```bash
   # Scalping experiment starting today
   bash setup.sh --prefix "scalp" --date "jul14"

   # Trend-following experiment on the same day — use a different prefix
   bash setup.sh --prefix "trend-v2" --date "jul14"
   ```

3. **Read these in-scope files only at first**: The repo is small. Read these files for full context:
   - `rules.md` — this file. Context and instructions. Do not modify.
   - `strategy.mq5` — the main file you modify. Signal logic, entry logic, indicator settings, risk parameters.
   - `backtest.ini` — mostly fixed (symbol, deposit, model). You may edit **only** `FromDate` and `ToDate` (strictly 1-month windows). All other fields: Do not modify.
   - `score.toml` — fixed scoring criteria. Do not modify.
   - `examples/` — reference strategy examples. Read for inspiration and patterns; Do not modify.
4. **Confirm and go**: Confirm setup looks good.

Once you get confirmation, kick off the experimentation.

---

## Experimentation

Each experiment compiles and backtests `strategy.mq5` using `backtest.ini` (symbol/deposit/model are fixed; date range may be rotated as allowed below).

**Strategy iteration** (edits to `strategy.mq5`) — always use:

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

**Cross-period eval** (same strategy, different month in `backtest.ini`) — always use, no flags:

```bash
bash eval.sh
```

`eval.sh` runs the same compile → backtest → metrics → score pipeline as `run.sh`, but **never commits** and takes **no arguments**. Use it only to check whether a strategy holds up on other 1-month windows. Do not use `run.sh` for evals, and do not use `eval.sh` when you have changed strategy logic (use `run.sh --commit "..."` for that).

**How many evals**: After a strategy looks strong on the training window (typically after a PASS commit), run a **sensible small set** of cross-period evals — enough distinct 1-month windows to confidently judge robustness vs overfitting, but not so many that evals dominate your time. A good default is about **3–4** different months (spread out, not just adjacent months), then stop and decide:

- If most hold up → treat the strategy as more legit and keep improving from that commit.
- If most fail or scores collapse → treat it as **overfitting**. Drop that committed strategy with `git reset --hard HEAD~1` (undoes only that latest PASS commit and restores the prior tree, including `output/best_pass.score`). Then restore `FromDate`/`ToDate` to the original training month if needed, and try a different idea — do not grind more eval months on the same overfit logic.

Do not re-eval the same month repeatedly, and do not burn dozens of windows hunting for a lucky PASS. Only use this reset for eval-confirmed overfitting of the **most recent** commit — never reset further back or rewrite older validated history.

**What you CAN do:**

- Modify `strategy.mq5` — this is one of the only files you can edit. Everything inside is fair game: indicator periods, signal logic, entry conditions, exit conditions, SL/TP levels, trailing logic, position sizing, or any aspect of the trading logic (**but must follow the hard constraints outlined below**).
- Modify **only** `FromDate` and `ToDate` in `backtest.ini` — and only as a **strictly 1-month** window (e.g. `2026.05.01`–`2026.05.31`, or `2026.06.01`–`2026.06.30`). Do not change any other field. After changing dates, run `bash eval.sh` (not `run.sh`) to score the unchanged strategy on that window. The point of rotating the date range is to re-test a passing strategy on different periods and check whether it holds up across time — i.e. that it is not just overfitting the initial window.
- Consult `mt5docs/` when unsure about MQL5 syntax or API usage. Read the files to find what you need — do not read them cover to cover:
  - `mql5book-docs.txt` — official language reference: syntax, event handlers (`OnInit`, `OnTick`, `OnTradeTransaction`), timeseries access (`iClose`, `CopyRates`, `CopyBuffer`), built-in indicators (`iMA`, `iRSI`, `iATR`, `iBands`, etc.), trade functions (`OrderSend`, positions, orders), account and market info.
  - `mql5book-algo.txt` — programming guide for traders: EA structure, order types, SL/TP/trailing stops, multi-timeframe logic, lot sizing, debugging, and practical implementation patterns.
- Consult `examples/` for reference only — they show possible approaches, not a template you must follow. Do not copy them blindly or assume your strategy should work the same way:
  - `example1.mq5` — simple EMA crossover baseline.
  - `example2.mq5` — BBMA multi-timeframe setup (M1 entry, M5 confirmation).
  - `example3.mq5` — EMA + RSI trend-confirmed entries with trailing exit.
  - `example4.mq5` — volume-confirmed engulfing pattern with session filter.
- **Optionally search the web** for trading strategies, setups, or useful partial ideas (filters, patterns, confluence tricks, session logic, etc.) — full strategies or fragments you can adapt and combine. Only do this if you have access to an internet/web search tool (built-in or via MCP). Treat search results as inspiration, not gospel: adapt anything you use to MQL5 and the hard constraints below. Skip this entirely if no such tool is available.

**What you CANNOT do:**

- Modify any file other than `strategy.mq5` and the allowed date fields in `backtest.ini`. These are all read-only:
  - `backtest.ini` — everything except `FromDate` / `ToDate` (symbol, deposit, model, etc.). Date windows must be exactly one calendar month; no multi-month, partial-month, or arbitrary ranges.
  - `score.toml` — scoring criteria that determine pass/fail.
  - `examples/` and `mt5docs/` — reference material only.
  - `run.sh`, `eval.sh`, `setup.sh` — pipeline and setup scripts.
  - `rules.md`, `README.md`, `.gitignore` — repo docs and config.
  - `output/` — anything created there by the pipeline (logs, reports, metrics, scores).
- Add external libraries or dependencies. You can only use what MQL5 natively provides.
- Use any function or action that modifies an open position's SL or TP after submission — this includes `TRADE_ACTION_SLTP`, `OrderModify`, `PositionModify`, or any equivalent. See the SL/TP immutability rule under Strategy hard constraints.
- Bypass `run.sh` / `eval.sh` or tamper with scoring. The score result printed by those scripts (driven by `score.toml`) is the ground truth metric.

**The goal is simple: maximize the score.** Edit `strategy.mq5`, then run `bash run.sh --commit "..."`. The script handles compile → backtest → metrics → score, prints a one-line result (e.g. `PASS (85.2 / 100)` or `FAIL (disqualified)`), and logs it to `output/scores.log`. A higher score is better. You do not commit manually — `run.sh` commits only when the score beats the pass threshold (80.0) and improves on the best PASS score so far (`output/best_pass.score`). Otherwise the change is discarded and nothing is committed. To check robustness across months, change only `FromDate`/`ToDate` and run `bash eval.sh` — evals never commit.

**Simplicity criterion**: All else being equal, simpler is better. A marginal score improvement that adds 50 lines of complex nested logic is probably not worth it. Removing a redundant condition and getting equal or better results is a great outcome — that's a simplification win. When evaluating whether to keep a change, weigh the complexity cost against the score improvement. A 0.5 score gain that adds confusing spaghetti entry conditions? Probably not worth it. A 0.5 score gain from cleaning up and tightening a condition? Definitely keep.

**The first run**: Your very first run should always be to establish the baseline, so compile and test the a baseline strategy if it exists (**verify it meets the hard constraints outlined below**) or write a new one from scratch, then compile and test it if baseline does not exist (also **verify it meets the hard constraints outlined below**).

---

## Logging results

Each run writes metrics for that run only to `output/metrics/strategy_report.json` — it is overwritten every time, not appended. The score summary is printed to the terminal, saved to `output/score.log`, and appended to `output/scores.log` for run history (`eval.sh` prefixes those lines with `EVAL`). The best PASS score used for commit decisions is stored in `output/best_pass.score` (updated only on a successful `run.sh` commit — evals never touch it).

---

## The experiment loop

The experiment runs on a dedicated branch (e.g. `scalp/jul14`).

LOOP FOREVER:

1. Look at the git state: the current branch/commit we're on.
2. Write or Tune `strategy.mq5` with an experimental idea by directly hacking the code (**verify it meets the hard constraints outlined below**).
3. Run the full pipeline:

   ```bash
   bash run.sh --commit "<short descriptive message>"
   ```

4. Read the result from the terminal — the `📋` summary line (e.g. `PASS (85.2 / 100)` or `FAIL (disqualified)`), plus whether `run.sh` printed `✔ Committed` or `✗ No commit`.
5. **Committed** — the score beat the pass threshold (80.0) and, if not the first PASS commit, the best PASS score so far. The change is already saved. Run a sensible batch of `bash eval.sh` on a few other 1-month windows (see **How many evals** above). If the eval pattern shows the strategy holds up, keep iterating to improve the score. If it looks like overfitting, run `git reset --hard HEAD~1` to drop that commit, restore the training date window, and go back to step 2 with a different idea.
6. **Not committed** — the run failed, was disqualified, scored below the threshold, or did not beat the best PASS score. No git commit was made; `strategy.mq5` still reflects your attempted change, so revert or edit it and try again.
7. Go back to step 2. Never stop. Always strive to maximize the score to its fullest.

The idea is that you are a completely autonomous researcher trying things out. Each commit on the branch is a validated improvement — `run.sh` handles that automatically. You focus on generating ideas and running the pipeline.

**Compile failures**: If the pipeline fails during compile, read `output/compile/strategy.log`, fix the issue in `strategy.mq5`, and re-run with `bash run.sh --commit "..."`. If the idea is fundamentally broken after a few attempts, move on to a different idea.

**Self-verification**: After a successful backtest, you may read `output/metrics/strategy_report.json` and `output/metrics/trade_report.json` to verify the strategy's correctness, trade outcomes, fixed SL/TP distances, lot-sizing sequence, and compliance with all hard constraints. Both files are automatically overwritten with fresh results after each completed run, so they always describe the latest run only. These generated reports are strictly read-only: use them for inspection and diagnosis only, and never modify, replace, delete, or otherwise tamper with them.

**Timeout**: Each full pipeline run should take a few minutes depending on the backtest date range. If a run hangs beyond 10 minutes, kill it, treat it as a failed run, and try something else.

**NEVER STOP**: Once the experiment loop has begun (after the initial setup), do NOT pause to ask the human if you should continue. Do NOT ask "should I keep going?" or "is this a good stopping point?". The human might be asleep, or away from their computer, and expects you to continue working *indefinitely* until manually stopped. You are autonomous. If you run out of ideas, think harder — consult `mt5docs/`, re-read previous near-misses, try combining improvements, explore more radical logic changes. The loop runs until the human interrupts you, period.

---

## Experiment ideas to explore

You have complete freedom to explore any trading strategy direction. This list is just a starting point — go beyond it:

- **Indicators**: Add, remove, swap, or replace any indicator entirely. Try momentum oscillators, volatility measures, volume-based signals, trend filters, or anything else MQL5 natively supports.
- **Indicator tuning**: Adjust periods, deviations, multipliers, or any parameter of any indicator in use.
- **Logic**: Rewrite entry and exit conditions from scratch if needed. Change signal types, confirmation requirements, bar-close vs tick logic, time filters, pattern detection, or anything governing when and why a trade fires.
- **Strategy direction**: You are not locked to the current strategy archetype. Pivot to trend-following, mean reversion, breakout, scalping, or any hybrid — or invent something entirely different.
- **Exit logic**: Use fixed SL/TP. Do not use trailing stops, time-based exits, signal-based exits, manual exits, partial closes, or any combination.
- **Web research (optional)**: If you have an internet/web search tool (built-in or MCP), you may look up strategies or combinations of ideas to try. Incomplete ideas still count — borrow a filter, pattern, or confirmation concept and wire it into your own logic under the hard constraints.

The possibilities are endless. Think freely.

---

## Strategy hard constraints

These are fixed rules. Every strategy you write or tune must strictly follow all of them — any code that violates these is invalid.

- **Fixed SL/TP distances for the entire run**: The strategy may choose its SL distance and corresponding TP distance, but it must choose them **once before the first trade** and use those exact same absolute price distances for every trade in the run. The distances may not be recalculated from volatility, indicators, balance, lot size, market conditions, or the individual entry price. For example, if the strategy chooses an SL of **60 pips = 6000 points = 60.00 in price** and a TP of **90 pips = 9000 points = 90.00 in price**, every buy must use `SL = entry price - 60.00` and `TP = entry price + 90.00`, and every sell must use `SL = entry price + 60.00` and `TP = entry price - 90.00`. Different trades may have different SL and TP **prices**, but their distances from their own entry prices must always be identical. If the chosen distances are invalid because of the symbol's minimum stop distance, skip the entry; never widen or otherwise alter the fixed distances for that trade.
- **Risk-to-reward**: Always **1:1.5 RR**: the one fixed TP distance chosen for the run must equal exactly 1.5 × the one fixed SL distance chosen for the run. This ratio and both distances must hold for every trade, with no exceptions. *If you risk 10 USD on the base lot, the take profit must target 15 USD.*
- **SL/TP are immutable once set**: after a position opens, its SL and TP may never be modified, for any reason — no trailing stops, no breakeven stops, no partial closes, no time-based early exits, no calls that alter an open position's SL/TP (`TRADE_ACTION_SLTP`, `OrderModify`, `PositionModify`, or equivalent). SL/TP are set once at `TRADE_ACTION_DEAL` time and never touched again. If you want the position to behave differently as price moves, express that in how SL distance is *calculated at entry* — not by editing the position afterward.
- **Symbol**: **USA100** only (fixed).
- **Timeframe**: **M1** only for entries (fixed). You may use other timeframes — or several in combination — for analysis, confluence, trend direction, or confirmation, but all trade entries must fire on **M1**.
- **Starting deposit**: 20 USD total.
- **Leverage**: **1:500** (fixed).
- **One trade at a time**: Only one open position is allowed. No new trade may be opened until the current one closes.
- **Dynamic lot sizing with a 1.5x scale factor**: Compute the **base lot once**, before the first trade, from the run's fixed SL distance so it risks at most **3 USD**. Store that value unchanged for the entire run. Lot sizes then move up or down the 1.5× ladder based on trade outcomes, but may never go below the stored base lot.
- **60.00 lot ceiling — cap and continue**: Lot size may never exceed **60.00**. If the next scaled lot would be above 60.00, use **60.00** instead. After a win at 60.00, the next trade stays at **60.00** (do not stop trading). After a loss, step back to the **previous trade's actual lot** on the history (see lot sizing rules below) — which may still be 60.00 if several capped trades were in a row — then continue. Never end the strategy solely because the ceiling was hit.

### Trade Outcome Definition

A trade has exactly one of two outcomes, determined solely by which fixed level was hit:

- **Win** = position closed because price reached the take-profit level set at entry.
- **Loss** = position closed because price reached the stop-loss level set at entry.

No other exit path is permitted. There is no "breakeven," "partial," "time-based," or "manual" exit.
If your logic cannot guarantee every trade ends at exactly one of these two levels, the logic is
invalid — fix the logic, don't add a third outcome category.

**Lot sizing rules in detail:**

What is fixed is the **risk amount** on the base position — at most **3 USD** — not a universal lot count. You are free to choose different fixed SL/TP distances when designing the strategy; keep **1:1.5 RR** and cap base risk at 3 USD. A tighter fixed stop allows a larger base lot for the same dollar risk; a wider fixed stop requires a smaller base lot. Compute the base lot **once before the first trade** from the chosen fixed SL distance and the symbol's tick/pip value, then store it. Do not recompute it for later trades.

Once you have a base lot, all subsequent trades scale from it by 1.5×. **After every multiplication or division, truncate downward to two decimal places; never round to nearest or upward.** The truncated result becomes the input to the next scaling step. Use `floor(rawLots × 100) / 100`, subject to the symbol's volume step without increasing the result. For example: `0.05 → 0.07 → 0.10 → 0.15 → 0.22 → 0.33`; `0.33 × 1.5 = 0.495`, so the next lot is `0.49`, and the following calculation starts from `0.49`.

Before placing a trade, determine its lot size in this exact order — stop at the first rule that applies:

1. If there is no previous closed trade (first trade of the run) → use the stored base lot.
2. If current balance < 20 USD → use the same stored base lot, regardless of the previous outcome. Continue using it for every trade while balance remains below 20 USD.
3. Otherwise, look at the most recently *closed* trade's outcome (per the Trade Outcome Definition above):
   - **Win** → take `truncate(previous lot × 1.5)` downward to two decimals, then apply the ceiling: `min(that value, 60.00)`.
   - **Loss** → use the lot size of the trade *before* that losing trade (step one level back on the actual-lot history). Never go below the stored base lot. If several consecutive trades were at 60.00, each loss steps back one history entry — so you may need multiple losses to leave 60.00 and return to the pre-ceiling lot.

Keep a history of the **actual lots placed** (after truncation and the 60.00 cap). Wins append the new capped lot; losses move one step back on that history (then clamp to base). Do not use raw uncapped `÷ 1.5` of a capped 60.00 to recover the pre-ceiling step — that would skip history (e.g. `60 / 1.5 = 40` is wrong if the prior trade was `41.64`).

- **Win** → next trade increases lot size by 1.5×, truncated downward to two decimals, then capped at 60.00 (e.g. if base is 0.05: 0.05 → 0.07 → 0.10 → 0.15 → 0.22 → ... → 60.00 → 60.00 → …).
- **Loss** → next trade uses the previous actual lot on the history (one step back), with the stored base lot as an absolute lower bound.
- **If balance falls below 20 USD** (account not yet blown): regardless of sequence, use exactly the stored base lot until balance recovers to at least 20 USD. Do not recompute the base lot.

There is no other case. Because every trade is defined to end in a win or a loss (see Trade Outcome Definition), no exit can fall outside this table.

> **Note:** Examples below use **0.05** as the base lot — that is one illustrative setup on USA100 with SL at **6000 points** and TP at **9000 points** (1:1.5 RR, ~3 USD risk), not a mandatory lot. Your base lot will differ if your SL distance differs; the scaling rules are the same.

**Example sequence** (assuming base lot = 0.05):

| Trade | Lots | Outcome | Next lots |
| --- | --- | --- | --- |
| 1 | 0.05 | Win | 0.07 |
| 2 | 0.07 | Win | 0.10 |
| 3 | 0.10 | Loss | 0.07 |
| 4 | 0.07 | Loss | 0.05 |
| 5 | 0.05 | Loss | 0.05 (balance now under 20 USD — stay at base) |

**Ceiling example** (same base; win streak near the cap):

| Trade | Lots | Outcome | Next lots | Notes |
| --- | --- | --- | --- | --- |
| … | 41.64 | Win | 60.00 | `41.64 × 1.5 = 62.46` → cap at 60.00 |
| N | 60.00 | Win | 60.00 | stay at ceiling |
| N+1 | 60.00 | Win | 60.00 | stay at ceiling |
| N+2 | 60.00 | Loss | 60.00 | step back one history entry (still 60.00) |
| N+3 | 60.00 | Loss | 60.00 | step back again (still 60.00) |
| N+4 | 60.00 | Loss | 41.64 | stepped back past the capped streak to the pre-ceiling lot |

Five consecutive losses from the base lot size may blow the account — the lot sizing logic must account for this reality.

---

## Full lot breakdown for 1:1.5 RR (example)

This table illustrates the 1.5× win streak **if base lot = 0.05** (USA100, SL **6000 points (60 pips)** / TP **9000 points (90 pips)**, ~3 USD risk). Your actual lot values will differ with different SL distances; the scaling pattern is the same.

> **Critical:** The number of steps and lot values in this table are specific to base lot **0.05**. A different base lot (from a different SL distance) will produce a different step count before hitting the **60.00** ceiling — but the same logic applies: scale by 1.5× on each win (truncate down to two decimals), cap each trade at **60.00** lots, and on further wins stay at **60.00**. Use this table as a reference for how to handle any base lot.

A single trade is hard-capped at **60.00 lots**. Do **not** split into multiple positions to exceed 60.00. When the scaled target would exceed 60.00, place **one** trade at 60.00 and keep going.

| Step | Lots |
| --- | --- |
| 1 | 0.05 |
| 2 | 0.07 |
| 3 | 0.10 |
| 4 | 0.15 |
| 5 | 0.22 |
| 6 | 0.33 |
| 7 | 0.49 |
| 8 | 0.73 |
| 9 | 1.09 |
| 10 | 1.63 |
| 11 | 2.44 |
| 12 | 3.66 |
| 13 | 5.49 |
| 14 | 8.23 |
| 15 | 12.34 |
| 16 | 18.51 |
| 17 | 27.76 |
| 18 | 41.64 |
| 19+ | 60.00 (cap; further wins stay at 60.00) |

> **Ceiling behavior**: At step 19, `41.64 × 1.5 = 62.46` would exceed the cap, so use **60.00**. Steps 20, 21, … remain **60.00** on continued wins. Losses step back through the actual-lot history (including any streak of 60.00 entries) until you return to a pre-ceiling lot such as 41.64, then continue the normal ladder. The strategy does **not** stop because the ceiling was reached.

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
