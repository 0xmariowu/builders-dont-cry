#!/usr/bin/env bash
# log-critical-op.sh — append destructive Bash commands to operations.log
#
# Called by bash-postuse-dispatcher.sh after Claude Code Bash tool runs.
# Invocation: log-critical-op.sh <cmd> [<cwd>]
#
# Critical pattern set (intentionally narrow — avoid logging routine commands):
#   - rm -rf <path>           (recursive delete)
#   - git push --force        (NOT --force-with-lease, which is safer)
#   - git push -f             (short form of --force)
#   - psql                    (Postgres direct invocation, often migrations)
#   - migrate                 (db migration commands generally)
#   - deploy                  (deployment commands)
#   - drop table              (sql)
#   - truncate                (sql)
#
# Output: appends one line to ${BDC_HOME:-$HOME/.bdc}/operations.log on match:
#   YYYY-MM-DDTHH:MM:SSZ\t<cwd>\t<cmd>
#
# Always exits 0 (advisory hook, never blocks tool execution).
#
# Usage:
#   log-critical-op.sh "<cmd>" [<cwd>]
#   log-critical-op.sh --self-test

set +e

LOG_FILE="${OPERATIONS_LOG:-${BDC_HOME:-$HOME/.bdc}/operations.log}"

# ─── Match logic ────────────────────────────────────────────────

is_critical() {
  local cmd="$1"
  # rm -rf / -fr / -Rf etc (with at least one arg)
  printf '%s' "$cmd" | grep -qE '\brm[[:space:]]+(-[A-Za-z]*r[A-Za-z]*f|-[A-Za-z]*f[A-Za-z]*r|-rf|-fr)\b' && return 0
  # git push with force flag (NOT --force-with-lease)
  if printf '%s' "$cmd" | grep -qE '\bgit[[:space:]]+push\b'; then
    # long form --force (but not --force-with-lease)
    printf '%s' "$cmd" | grep -qE -- '--force([^-]|$)' && return 0
    # short form -f as standalone arg
    printf '%s' "$cmd" | grep -qE '(^|[[:space:]])-f([[:space:]]|$)' && return 0
  fi
  # psql / migrate / deploy / drop table / truncate
  printf '%s' "$cmd" | grep -qiE '\b(psql|migrate|deploy)\b' && return 0
  printf '%s' "$cmd" | grep -qiE '\bdrop[[:space:]]+table\b' && return 0
  printf '%s' "$cmd" | grep -qiE '\btruncate\b' && return 0
  return 1
}

# ─── Main ───────────────────────────────────────────────────────

main() {
  local cmd="${1:-}"
  local cwd="${2:-$PWD}"

  [ -z "$cmd" ] && return 0

  if is_critical "$cmd"; then
    mkdir -p "$(dirname "$LOG_FILE")"
    printf '%s\t%s\t%s\n' \
      "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      "$cwd" \
      "$cmd" \
      >> "$LOG_FILE"
  fi
  return 0
}

# ─── Self-test ──────────────────────────────────────────────────

cmd_self_test() {
  local TMP
  TMP=$(mktemp -d)
  export OPERATIONS_LOG="$TMP/test.log"

  local pass=0 fail=0

  check() {
    local name="$1"; shift
    if "$@"; then
      echo "  ✓ $name"
      pass=$((pass+1))
    else
      echo "  ✗ $name"
      fail=$((fail+1))
    fi
  }

  echo "[self-test] log-critical-op.sh"

  # ── Should match (write to log) ──
  > "$OPERATIONS_LOG"
  bash "$0" "rm -rf /tmp/foo" "/workspace/test"
  check "rm -rf logged" grep -q 'rm -rf /tmp/foo' "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "git push --force origin main" "/repo"
  check "git push --force logged" grep -q 'git push --force' "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "git push -f origin main" "/repo"
  check "git push -f logged" grep -q 'git push -f' "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "psql -c 'SELECT 1'" "/repo"
  check "psql logged" grep -q 'psql' "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "alembic upgrade head" "/repo"
  check "migrate-implicit kept off" test ! -s "$OPERATIONS_LOG"   # alembic doesn't say "migrate"

  > "$OPERATIONS_LOG"
  bash "$0" "alembic migrate head" "/repo"
  check "migrate keyword logged" grep -q 'migrate' "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "DROP TABLE users" "/db"
  check "DROP TABLE logged (case-insensitive)" grep -q 'DROP TABLE' "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "TRUNCATE events" "/db"
  check "TRUNCATE logged" grep -q 'TRUNCATE' "$OPERATIONS_LOG"

  # ── Should NOT match ──
  > "$OPERATIONS_LOG"
  bash "$0" "git push --force-with-lease origin main" "/repo"
  check "force-with-lease NOT logged (safer variant)" test ! -s "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "git push origin main" "/repo"
  check "plain git push NOT logged" test ! -s "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "rm hello.txt" "/tmp"
  check "rm without -rf NOT logged" test ! -s "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "ls -la /tmp" "/tmp"
  check "ls NOT logged" test ! -s "$OPERATIONS_LOG"

  > "$OPERATIONS_LOG"
  bash "$0" "" "/tmp"
  check "empty cmd → no log" test ! -s "$OPERATIONS_LOG"

  # ── Format ──
  # Use [[:space:]] instead of \t — GNU grep -E does not interpret \t as a
  # literal tab (BSD grep on macOS does, masking this bug locally).
  # Caught by 2026-04-28 e2b run on Linux.
  > "$OPERATIONS_LOG"
  bash "$0" "rm -rf /tmp/foo" "/some/cwd"
  local line
  line=$(cat "$OPERATIONS_LOG")
  check "log format: ISO timestamp + tab + cwd + cmd" \
    bash -c "printf '%s\n' \"$line\" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z[[:space:]]+/some/cwd[[:space:]]+rm'"

  rm -rf "$TMP"
  if [ "$fail" -eq 0 ]; then
    echo "[self-test] all $pass cases passed"
    return 0
  fi
  echo "[self-test] $fail of $((pass+fail)) cases failed"
  return 1
}

case "${1:-}" in
  --self-test|self-test) cmd_self_test ;;
  *) main "$@" ;;
esac
