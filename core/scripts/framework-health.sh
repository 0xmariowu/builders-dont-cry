#!/usr/bin/env bash
# framework-health.sh — one local health check for the Claude BDC.

set -u

TMPDIR_HEALTH=$(mktemp -d)
FAILURES=0
WARNINGS=0

cleanup() {
  rm -rf "$TMPDIR_HEALTH"
}
trap cleanup EXIT

run_hard() {
  local name="$1"
  shift
  local log="$TMPDIR_HEALTH/${name//[^A-Za-z0-9_.-]/_}.log"

  printf '[framework-health] %-36s ' "$name"
  if "$@" >"$log" 2>&1; then
    echo "OK"
    return 0
  fi

  echo "FAIL"
  sed 's/^/  /' "$log" >&2
  FAILURES=$((FAILURES + 1))
  return 1
}

run_warning_only() {
  local name="$1"
  shift
  local log="$TMPDIR_HEALTH/${name//[^A-Za-z0-9_.-]/_}.log"

  printf '[framework-health] %-36s ' "$name"
  if ! "$@" >"$log" 2>&1; then
    echo "FAIL"
    sed 's/^/  /' "$log" >&2
    FAILURES=$((FAILURES + 1))
    return 1
  fi

  if [ -s "$log" ]; then
    echo "WARN"
    sed 's/^/  /' "$log" >&2
    WARNINGS=$((WARNINGS + 1))
    return 0
  fi

  echo "OK"
}

run_hard "plan-lint self-test" bash "${BDC_HOME:-$HOME/.bdc}/scripts/plan-lint.sh" --self-test
run_hard "active-plan-resolver self-test" bash "${BDC_HOME:-$HOME/.bdc}/scripts/active-plan-resolver.sh" --self-test
run_hard "execute-step-packet self-test" bash "${BDC_HOME:-$HOME/.bdc}/scripts/step-packet.sh" --self-test
run_hard "execute-scope-check self-test" bash "${BDC_HOME:-$HOME/.bdc}/scripts/scope-check.sh" --self-test
run_hard "execute-evidence self-test" bash "${BDC_HOME:-$HOME/.bdc}/scripts/evidence.sh" --self-test
run_hard "skill-lint all" bash "${BDC_HOME:-$HOME/.bdc}/scripts/skill-lint.sh" --all
run_hard "skill-frontmatter owned" bash "${BDC_HOME:-$HOME/.bdc}/scripts/skill-frontmatter-lint.sh" --owned-only
run_hard "skill-quality check" bash "${BDC_HOME:-$HOME/.bdc}/scripts/skill-quality-check.sh"
run_hard "worktree-cleanup self-test" bash "${BDC_HOME:-$HOME/.bdc}/scripts/worktree-cleanup.sh" --self-test
run_hard "hook-health self-test" bash "${BDC_HOME:-$HOME/.bdc}/scripts/hook-health-check.sh" --self-test
run_hard "rule-lint strict-kernel" bash "${BDC_HOME:-$HOME/.bdc}/scripts/rule-lint.sh" --strict-kernel
run_warning_only "rule-lint advisory" bash -c 'set -o pipefail; RULE_LINT_MAX_WARN=12 bash "${BDC_HOME:-$HOME/.bdc}/scripts/rule-lint.sh" --advisory --respect-allowlist | sed "/^rule-lint advisory OK:/d"'
run_warning_only "hook-health no-arg" bash "${BDC_HOME:-$HOME/.bdc}/scripts/hook-health-check.sh"

if [ "$FAILURES" -gt 0 ]; then
  echo "[framework-health] FAILED: $FAILURES hard failure(s), $WARNINGS warning(s)" >&2
  exit 1
fi

if [ "$WARNINGS" -gt 0 ]; then
  echo "[framework-health] OK with $WARNINGS warning(s)"
else
  echo "[framework-health] OK"
fi
