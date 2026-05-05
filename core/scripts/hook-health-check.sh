#!/usr/bin/env bash
# hook-health-check.sh — Verify hook dependencies and destructive-hook semantics.
#
# No args: warning-only dependency check for SessionStart/orchestrator.
# --self-test: hard-fail semantic checks for Claude settings.json and block-destructive.

set -euo pipefail

warn() {
  echo "[Health] WARNING: $*" >&2
}

fail() {
  echo "[Health] FAIL: $*" >&2
}

resolve_settings_path() {
  if [ -n "${BDC_SETTINGS:-}" ]; then
    printf '%s\n' "$BDC_SETTINGS"
    return 0
  fi

  local home="${BDC_HOME:-$HOME/.bdc}"
  local parent
  parent="$(cd "$(dirname "$home")" 2>/dev/null && pwd || true)"

  if [ -n "$parent" ] && [ -f "$parent/.claude/settings.json" ]; then
    printf '%s\n' "$parent/.claude/settings.json"
    return 0
  fi

  if [ -f "$home/settings.json" ]; then
    printf '%s\n' "$home/settings.json"
    return 0
  fi

  if [ -f "$HOME/.claude/settings.json" ]; then
    printf '%s\n' "$HOME/.claude/settings.json"
    return 0
  fi

  printf '%s\n' "$parent/.claude/settings.json"
}

check_dependencies_warning_only() {
  local warnings=0

  # Check pnpm (required by project build scripts)
  if ! command -v pnpm &>/dev/null; then
    warn "pnpm not found — project builds may fail"
    warnings=$((warnings + 1))
  fi

  # Check npx (post-edit typecheck dependency)
  if ! command -v npx &>/dev/null; then
    warn "npx not found — typecheck hook will fail"
    warnings=$((warnings + 1))
  fi

  # Check node (all JS hooks depend on it)
  if ! command -v node &>/dev/null; then
    warn "node not found — JS hooks will fail"
    warnings=$((warnings + 1))
  fi

  # Check jq because self-tests and several BDC scripts rely on it.
  if ! command -v jq &>/dev/null; then
    warn "jq not found — hook/settings semantic checks cannot run"
    warnings=$((warnings + 1))
  fi

  # Check hook scripts exist (scripts referenced by settings.json and core dispatch).
  for script in \
    post-edit-combined.js \
    push-gate.sh \
    agent-routing-guard.sh \
    bash-postuse-dispatcher.sh \
    worktree-cleanup.sh \
    orchestrator.sh \
    session-resume-prompt.sh \
    skill-trigger-hint.sh \
    block-destructive.sh
  do
    if [ ! -f "${BDC_HOME:-$HOME/.bdc}/scripts/$script" ]; then
      warn "$script not found"
      warnings=$((warnings + 1))
    fi
  done

  if [ "$warnings" -gt 0 ]; then
    echo "[Health] $warnings warning(s) found. Some hooks may not work correctly." >&2
  fi

  return 0
}

check_settings_semantics() {
  local settings
  settings="$(resolve_settings_path)"
  if [ ! -f "$settings" ]; then
    fail "Claude settings.json not found at $settings"
    return 1
  fi
  if ! command -v jq >/dev/null 2>&1; then
    fail "jq is required for settings semantic check"
    return 1
  fi
  if ! jq -e '
    (.permissions.deny // []) as $deny
    | ($deny | index("Read(**/.env)"))
    and ($deny | index("Read(**/.env.*)"))
    and ($deny | index("Read(~/.config/*secret*)"))
    and ($deny | index("Read(**/*.pem)"))
    and ($deny | index("Edit(**/.env)"))
  ' "$settings" >/dev/null; then
    fail "settings.json missing required permissions.deny secret rules"
    return 1
  fi

  if ! jq -e '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[] | select((has("if") | not) and (.command | contains("block-destructive.sh")))' "$settings" >/dev/null; then
    fail "settings.json missing full Bash PreToolUse blocker: matcher Bash + no if + block-destructive.sh"
    return 1
  fi
}

check_block_destructive_fixtures() {
  local blocker="${BDC_HOME:-$HOME/.bdc}/scripts/block-destructive.sh"
  if [ ! -x "$blocker" ]; then
    fail "block-destructive.sh is missing or not executable"
    return 1
  fi

  if printf '{"tool_input":{"command":"rm -rf /tmp/example-documents"}}\n' | bash "$blocker" >/tmp/hook-health-blocker-deny.out 2>&1; then
    fail "block-destructive.sh allowed non-whitelisted rm -rf"
    return 1
  fi

  if ! printf '{"tool_input":{"command":"rm -rf node_modules"}}\n' | bash "$blocker" >/tmp/hook-health-blocker-allow.out 2>&1; then
    fail "block-destructive.sh blocked whitelisted node_modules cleanup"
    return 1
  fi

  if printf '{"tool_input":{"command":"git push --force origin main"}}\n' | bash "$blocker" >/tmp/hook-health-force-deny.out 2>&1; then
    fail "block-destructive.sh allowed git push --force"
    return 1
  fi

  if ! printf '{"tool_input":{"command":"git push --force-with-lease origin main"}}\n' | bash "$blocker" >/tmp/hook-health-force-lease-allow.out 2>&1; then
    fail "block-destructive.sh blocked git push --force-with-lease"
    return 1
  fi

  if printf '{"tool_input":{"command":"psql -c '\''drop table users'\''"}}\n' | bash "$blocker" >/tmp/hook-health-sql-deny.out 2>&1; then
    fail "block-destructive.sh allowed destructive SQL"
    return 1
  fi

  if printf '{"tool_input":{"command":"pnpm run deploy"}}\n' | bash "$blocker" >/tmp/hook-health-deploy-deny.out 2>&1; then
    fail "block-destructive.sh allowed deploy command"
    return 1
  fi

  if ! printf '{"tool_input":{"command":"rg deploy ${BDC_HOME:-$HOME/.bdc}"}}\n' | bash "$blocker" >/tmp/hook-health-search-allow.out 2>&1; then
    fail "block-destructive.sh blocked read-only deploy search"
    return 1
  fi
}

cmd_self_test() {
  check_settings_semantics
  check_block_destructive_fixtures
  echo "[Health] self-test OK"
}

case "${1:-}" in
  --self-test)
    cmd_self_test
    ;;
  "")
    check_dependencies_warning_only
    ;;
  *)
    echo "usage: hook-health-check.sh [--self-test]" >&2
    exit 2
    ;;
esac
