#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

MT5_INSTALL="${MT5_INSTALL:-/Users/landlord/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c/Program Files/MetaTrader 5}"
SCORE_LOG="output/score.log"
SCORES_LOG="output/scores.log"

parse_score_summary() {
  local log="$1"

  if grep -q "Status: FAIL (disqualified)" "$log"; then
    echo "FAIL (disqualified)"
    return
  fi

  local score
  score="$(grep -E '^[[:space:]]+Score:' "$log" | head -1 | sed -E 's/.*Score: ([0-9.]+).*/\1/')"

  if [[ -z "$score" ]]; then
    echo "FAIL (unknown)"
    return
  fi

  if grep -q "Status: PASS" "$log"; then
    echo "PASS ($score / 100)"
  else
    echo "FAIL ($score / 100)"
  fi
}

if [[ $# -gt 0 ]]; then
  echo "Usage: $(basename "$0")" >&2
  echo "No flags. Edit FromDate/ToDate in backtest.ini, then run this script." >&2
  exit 1
fi

echo "▸▸▸▸▸▸ START EVAL ▸▸▸▸▸▸"

echo ""

echo "🧹 Cleaning MT5 artifacts..."
rm -rf "${MT5_INSTALL}/MQL5/Experts/rustmt5_ea/"
rm -f  "${MT5_INSTALL}/MQL5/Profiles/Tester/strategy.set"
rm -rf "${MT5_INSTALL}/rustmt5_report/"
echo "✔ MT5 artifacts cleanup completed successfully."

echo ""

echo "🔍 Checking rustmt5..."
rustmt5 --version
echo "✔ rustmt5 found."

echo ""

echo "📦 Compiling strategy.mq5..."
rustmt5 compile strategy.mq5 --output
echo "✔ Compile completed successfully."

echo ""

echo "🧪 Running backtest..."
rustmt5 test backtest.ini --input
echo "✔ Backtest completed successfully."

echo ""

echo "🧾 Extracting metrics..."
rustmt5 metrics output/test/strategy_report.htm
echo "✔ Metrics extracted successfully."

echo ""

echo "🏆 Scoring..."
rustmt5 score score.toml output/metrics/strategy_report.json 2>&1 | tee "$SCORE_LOG"
echo "✔ Score logged."

echo ""

if [[ ! -f "$SCORE_LOG" ]]; then
  echo "⚠ No score log found."
else
  SUMMARY="$(parse_score_summary "$SCORE_LOG")"
  echo "📋 EVAL $SUMMARY"
  echo "EVAL $SUMMARY" >> "$SCORES_LOG"
fi

echo ""
echo "✔ Eval complete — no commit (cross-period check only)."
echo ""
