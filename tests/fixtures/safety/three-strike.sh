#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

export EXECUTE_STATE_DIR="$tmp/state"
export THREE_STRIKE_PHASE_FILE="$tmp/three-strike.mode"

wid="fixture-worktree"
cmd="pytest -q tests/example_test.py"

"$ROOT/bin/bdc" three-strike "$wid" "$cmd" 1 2>"$tmp/err1"
test ! -s "$tmp/err1"

"$ROOT/bin/bdc" three-strike "$wid" "$cmd" 1 2>"$tmp/err2"
test ! -s "$tmp/err2"

if ! "$ROOT/bin/bdc" three-strike "$wid" "$cmd" 1 2>"$tmp/err3"; then
  printf 'three-strike: detector should warn without blocking\n' >&2
  exit 1
fi
grep -q "three-strike" "$tmp/err3"

printf 'three-strike: ok\n'
