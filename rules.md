# autoresearch — MT5 Strategy Edition (A+)

This is an experiment to have the LLM do its own trading strategy research.

## Setup

To set up a new experiment, work with the user to:

1. **Agree on a run tag**: propose a tag based on today's date (e.g. `jun1`). The branch `autoresearch/<tag>` must not already exist — this is a fresh run.
2. **Verify rustmt5 is installed**: Run the version check first. If it fails, stop immediately and tell the user to install `rustmt5` from https://github.com/felixLandlord/rustmt5 before continuing.
   ```
   rustmt5 --version
   ```
3. **Create the branch**: `git checkout -b autoresearch/<tag>` from current main.
4. **Read the in-scope files**: The repo is small. Read these files for full context:
   - `rules.md` — this file. Context and instructions.
   - `strategy.mq5` — the file you modify. Signal logic, entry logic, indicator settings, risk parameters.
   - `backtest.ini` — fixed constants: symbol, date range, deposit, model. Do not modify.
   - `score.toml` — fixed scoring criteria. Do not modify.
   - `mt5docs/` — MQL5 reference documentation. Consult when unsure about API usage, indicator parameters, or order handling.
5. **Confirm and go**: Confirm setup looks good.

Once you get confirmation, kick off the experimentation.

---

## Experimentation

Each experiment compiles and backtests `strategy.mq5` using the fixed `backtest.ini` config. The four commands must always be run **in this exact order**:

```bash
# Step 1 — Compile
rustmt5 compile strategy.mq5 --output

# Step 2 — Backtest
rustmt5 test backtest.ini

# Step 3 — Extract metrics
rustmt5 metrics output/test/strategy_report.htm \
  --append output/metrics/strategy_report.json

# Step 4 — Score
rustmt5 score score.toml output/metrics/strategy_report.json
```

**What you CAN do:**
- Modify `strategy.mq5` — this is the only file you edit. Everything inside is fair game: indicator periods, signal logic, entry conditions, exit conditions, SL/TP levels, trailing logic, position sizing, or any aspect of the trading logic.
- Consult `mt5docs/` for MQL5 API guidance, indicator buffer indices, order management syntax, and any implementation details you are unsure about.

**What you CANNOT do:**
- Modify `backtest.ini`. It is read-only. It contains the fixed symbol, date range, deposit, and testing model.
- Modify `score.toml`. It is read-only. It defines the scoring criteria that determine pass/fail.
- Add external libraries or dependencies. You can only use what MQL5 natively provides.
- Modify the scoring harness. The `rustmt5 score` output is the ground truth metric.

**The goal is simple: maximize the score printed by `rustmt5 score`.** The score is printed to the terminal at the end of Step 4 — read it there. A higher score is better. Whether a run is a `keep` or `discard` is determined entirely by whether the score improved over the current baseline.

**Simplicity criterion**: All else being equal, simpler is better. A marginal score improvement that adds 50 lines of complex nested logic is probably not worth it. Removing a redundant condition and getting equal or better results is a great outcome — that's a simplification win. When evaluating whether to keep a change, weigh the complexity cost against the score improvement. A 0.5 score gain that adds confusing spaghetti entry conditions? Probably not worth it. A 0.5 score gain from cleaning up and tightening a condition? Definitely keep.

**The first run**: Your very first run should always be to establish the baseline, so compile and test the strategy as-is without any modifications.

---

## Running the pipeline

Run all four steps sequentially and redirect output so it does not flood your context:

```bash
rustmt5 compile strategy.mq5 --output > run.log 2>&1 && \
rustmt5 test backtest.ini >> run.log 2>&1 && \
rustmt5 metrics output/test/strategy_report.htm \
  --append output/metrics/strategy_report.json >> run.log 2>&1 && \
rustmt5 score score.toml output/metrics/strategy_report.json 2>&1 | tee -a run.log
```

The score is printed by the final `rustmt5 score` command. Extract it from the log:

```bash
grep -i "score\|pass\|fail" run.log | tail -5
```

---

## Logging results

When an experiment is done, it is automatically logged into `output/metrics/strategy_report.json`. Subsequent runs append to this file automatically.

---

## The experiment loop

The experiment runs on a dedicated branch (e.g. `autoresearch/jun1`).

LOOP FOREVER:

1. Look at the git state: the current branch/commit we're on.
2. Tune `strategy.mq5` with an experimental idea by directly hacking the code.
3. `git add . && git commit -m "<short description of change>"`
4. Run the full pipeline:
   ```
   rustmt5 compile strategy.mq5 --output > run.log 2>&1 && \
   rustmt5 test backtest.ini --input >> run.log 2>&1 && \
   rustmt5 metrics output/test/strategy_report.htm \
     --append output/metrics/strategy_report.json >> run.log 2>&1 && \
   rustmt5 score score.toml output/metrics/strategy_report.json 2>&1 | tee -a run.log
   ```
5. Read the score: `grep -i "score\|pass\|fail" run.log | tail -5`
6. If the grep output is empty or the compile step failed, the run crashed. Run `tail -n 60 run.log` to read the error and attempt a fix. If you cannot get things to work after a few attempts, give up on that idea.
7. If the score improved (higher), you "advance" the branch — the commit stays.
8. If the score is equal or worse, `git reset --hard HEAD~1` to revert to the previous commit.

The idea is that you are a completely autonomous researcher trying things out. If they work, keep. If they don't, discard. You are advancing the branch so that each commit on it is a validated improvement.

**Compile failures**: If Step 1 fails, read the compile log (`grep -i "error" run.log`), fix the syntax issue in `strategy.mq5`, amend the commit (`git commit --amend`), and re-run. If the idea is fundamentally broken after a few attempts, revert and move on.

**Timeout**: Each full pipeline run should take a few minutes depending on the backtest date range. If a run hangs beyond 10 minutes, kill it, treat it as a crash, revert, and try something else.

**NEVER STOP**: Once the experiment loop has begun (after the initial setup), do NOT pause to ask the human if you should continue. Do NOT ask "should I keep going?" or "is this a good stopping point?". The human might be asleep, or away from their computer, and expects you to continue working *indefinitely* until manually stopped. You are autonomous. If you run out of ideas, think harder — consult `mt5docs/`, re-read previous near-misses, try combining improvements, explore more radical logic changes. The loop runs until the human interrupts you, period.

---

## Experiment ideas to explore

When you need inspiration, consider any of the following angles. This list is not exhaustive — treat it as a starting point, not a ceiling:

**Indicator tuning**
- Adjust BB period (16–25) or deviation (1.5–2.5)
- Adjust MA5/MA10 periods for the cross signals
- Change MA50 period — does a faster or slower trend filter help?

**Signal logic**
- Add a confirmation: only fire the buy signal if price is below MA50 (downtrend reversal context)
- Require the cross to hold for N bars before activating the signal
- Add a time-of-day filter (e.g. only trade during certain market sessions)

**Entry pattern logic**
- Require volume confirmation on the engulfing candle (if volume data is available)
- Relax or tighten the consecutive candle count (3 vs 4 vs 5)
- Add a minimum body size filter on the engulfing candle

**Risk management**
- Adjust SL from 5000 to a tighter or wider value
- Adjust TP ratio (e.g. 1:2 vs 1:1.5 vs 1:3)
- Adjust the break-even trigger distance
- Change trailing step or trail distance
- Try a fixed lot size vs percentage of equity

**Exit logic**
- Add a hard time-based exit (close after N bars if not hit TP/SL)
- Exit on opposite signal rather than waiting for SL/TP
- Close partial position at 50% of TP

---

As an example use case, a user might leave you running while they sleep. Each full pipeline run might take 5–10 minutes, so you can run approximately 6–20+ experiments overnight. The user then wakes up to a git history of validated strategy improvements — all completed while they slept.
