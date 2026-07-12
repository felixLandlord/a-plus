#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

BASE_BRANCH="${BASE_BRANCH:-base_strict}"

usage() {
  echo "Usage: $(basename "$0") --prefix \"name\" --date \"tag\"" >&2
  exit 1
}

branch_exists() {
  local branch="$1"

  git show-ref --verify --quiet "refs/heads/${branch}" && return 0
  git show-ref --verify --quiet "refs/remotes/origin/${branch}" && return 0
  return 1
}

PREFIX=""
DATE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix)
      shift
      [[ $# -gt 0 ]] || usage
      PREFIX="$1"
      shift
      ;;
    --date)
      shift
      [[ $# -gt 0 ]] || usage
      DATE="$1"
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      ;;
  esac
done

[[ -n "$PREFIX" && -n "$DATE" ]] || usage
[[ "$PREFIX" != */* && "$DATE" != */* ]] || { echo "✗ prefix and date must not contain '/'." >&2; exit 1; }

BRANCH="${PREFIX}/${DATE}"

echo "▸▸▸▸▸▸ START SETUP ▸▸▸▸▸▸"

echo ""

echo "🔍 Checking git..."
git --version
git rev-parse --is-inside-work-tree >/dev/null
echo "✔ git found."

echo ""

echo "🌿 Target branch: ${BRANCH}"
echo "🌿 Base branch:   ${BASE_BRANCH}"

echo ""

echo "🔍 Checking if branch already exists..."
git fetch origin --quiet 2>/dev/null || true

if branch_exists "$BRANCH"; then
  echo "✗ Branch '${BRANCH}' already exists locally or on origin." >&2
  echo "  Use a new --prefix or wait until the next day for a new --date." >&2
  exit 1
fi
echo "✔ Branch name is available."

echo ""

if [[ -n "$(git status --porcelain)" ]]; then
  echo "📦 Stashing local changes..."
  git stash push -u -m "setup.sh: auto-stash before ${BRANCH}"
  echo "✔ Changes stashed."
else
  echo "✔ Working tree clean — nothing to stash."
fi

echo ""

echo "🔀 Checking out ${BASE_BRANCH}..."
git checkout "$BASE_BRANCH"
echo "✔ On ${BASE_BRANCH}."

echo ""

echo "🌱 Creating branch ${BRANCH}..."
git checkout -b "$BRANCH"
echo "✔ Branch ${BRANCH} created and checked out."

echo ""
