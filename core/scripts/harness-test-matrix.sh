#!/usr/bin/env bash
# BDC-test-matrix.sh — local deterministic test matrix for the Claude BDC.
#
# Default matrix is intentionally local-only:
#   - no real E2B sandboxes
#   - no paid model calls
#   - no network-only checks
#   - no destructive operations

set -u

ROOT="${ROOT:-${BDC_HOME:-$HOME/.bdc}}"
TMPDIR_MATRIX=$(mktemp -d)
FAILURES=0
TOTAL=0

cleanup() {
  rm -rf "$TMPDIR_MATRIX"
}
trap cleanup EXIT

run_case() {
  local name="$1"
  shift
  local log="$TMPDIR_MATRIX/${name//[^A-Za-z0-9_.-]/_}.log"

  TOTAL=$((TOTAL + 1))
  printf '[BDC-test] %-42s ' "$name"
  if "$@" >"$log" 2>&1; then
    echo "OK"
    return 0
  fi

  echo "FAIL"
  sed 's/^/  /' "$log" >&2
  FAILURES=$((FAILURES + 1))
  return 1
}

run_case "framework-health" bash "$ROOT/scripts/framework-health.sh"
run_case "skill-quality self-test" bash "$ROOT/scripts/skill-quality-check.sh" --self-test
run_case "skill-quality current" bash "$ROOT/scripts/skill-quality-check.sh"
run_case "skill-lint self-test" bash "$ROOT/scripts/skill-lint.sh" --self-test
run_case "rule-lint self-test" bash "$ROOT/scripts/rule-lint.sh" --self-test
run_case "block-destructive self-test" bash "$ROOT/scripts/block-destructive.sh" --self-test
run_case "bash-postuse self-test" bash "$ROOT/scripts/bash-postuse-dispatcher.sh" --self-test
run_case "log-critical-op self-test" bash "$ROOT/scripts/log-critical-op.sh" --self-test
run_case "public-sanitize self-test" bash "$ROOT/scripts/public-sanitize-check.sh" --self-test
run_case "push-gate public sanitize self-test" bash "$ROOT/scripts/push-gate.sh" --self-test-public-sanitize
run_case "skill-zero-delete self-test" bash "$ROOT/scripts/skill-zero-delete-check.sh" --self-test
run_case "three-strike self-test" bash "$ROOT/scripts/three-strike-detector.sh" --self-test
if [ -d "$ROOT/tests" ]; then
  run_case "local matrix" bash "$ROOT/tests/local-matrix.sh"
  run_case "offline maintainer gate" bash "$ROOT/tests/e2b/run-all.sh" --offline
fi
run_case "diff whitespace" git -C "$ROOT" diff --check

if [ "$FAILURES" -gt 0 ]; then
  echo "[BDC-test] FAILED: $FAILURES/$TOTAL case(s) failed" >&2
  exit 1
fi

echo "[BDC-test] OK: $TOTAL/$TOTAL case(s) passed"
