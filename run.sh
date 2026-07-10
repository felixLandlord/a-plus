#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

MT5_INSTALL="${MT5_INSTALL:-/Users/landlord/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c/Program Files/MetaTrader 5}"
SCORE_LOG="output/score.log"
SCORES_LOG="output/scores.log"
BEST_PASS_FILE="output/best_pass.score"
PASS_THRESHOLD=80.0

score_gt() {
  awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'
}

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

parse_numeric_score() {
  local summary="$1"
  sed -E 's/^(PASS|FAIL) \(([0-9.]+) \/ 100\)/\2/' <<<"$summary"
}

# O(1) — single number stored on successful commit
best_pass_score() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  tr -d '[:space:]' <"$file"
}

write_best_pass_score() {
  local file="$1"
  local score="$2"
  mkdir -p "$(dirname "$file")"
  printf '%s\n' "$score" >"$file"
}

usage() {
  echo "Usage: $(basename "$0") --commit \"message\"" >&2
  exit 1
}

COMMIT_MSG=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --commit)
      shift
      [[ $# -gt 0 ]] || usage
      COMMIT_MSG="$1"
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      ;;
  esac
done

[[ -n "$COMMIT_MSG" ]] || usage

echo "▸▸▸▸▸▸ START RUN ▸▸▸▸▸▸"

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

echo "🔍 Checking git..."
git --version
echo "✔ git found."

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
  echo "⚠ No score log found, skipping score check."
else
  SUMMARY="$(parse_score_summary "$SCORE_LOG")"
  BEST_PASS="$(best_pass_score "$BEST_PASS_FILE")"

  echo "📋 $SUMMARY"
  echo "$SUMMARY" >> "$SCORES_LOG"

  if [[ "$SUMMARY" == "FAIL (disqualified)" || "$SUMMARY" == "FAIL (unknown)" ]]; then
    echo "✗ No commit — score not available."
  else
    NEW_SCORE="$(parse_numeric_score "$SUMMARY")"

    if score_gt "$NEW_SCORE" "$PASS_THRESHOLD" && { [[ -z "$BEST_PASS" ]] || score_gt "$NEW_SCORE" "$BEST_PASS"; }; then
      git add .
      git commit -m "[score: ${NEW_SCORE}] ${COMMIT_MSG}"
      write_best_pass_score "$BEST_PASS_FILE" "$NEW_SCORE"
      echo "✔ Committed — score ${NEW_SCORE} > ${PASS_THRESHOLD}${BEST_PASS:+ and > best pass ${BEST_PASS}}."
    else
      echo "✗ No commit — score ${NEW_SCORE} must be > ${PASS_THRESHOLD}${BEST_PASS:+ and > best pass ${BEST_PASS}}."
    fi
  fi
fi

echo ""
