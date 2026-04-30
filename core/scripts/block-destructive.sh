#!/usr/bin/env bash
# block-destructive.sh — PreToolUse hook for high-risk Bash commands.
#
# Runs for every Bash command. Exit 0 = allow. Exit 2 = block and show the
# reason to Claude/user. This is intentionally narrow: normal read-only
# commands containing words like "deploy" should keep working.
#
# Usage:
#   stdin <Claude Code hook JSON>
#   block-destructive.sh --self-test

set +e

WHITELIST='node_modules|\.next|/dist["/]|/build["/]|coverage|\.turbo|\.cache|__pycache__|\.tmp|\.parcel-cache|\.nuxt|\.output|\.venv|\.pytest_cache|\.bats-run'

if [ "${1:-}" = "--command" ]; then
  cli_command="${2:-}"
  shift 2
  approved=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --approved) approved=1; shift ;;
      *) echo "block-destructive: unknown arg: $1" >&2; exit 3 ;;
    esac
  done
  if [ "$approved" = "1" ]; then
    echo "approved destructive command"
    exit 0
  fi
  payload=$(jq -nc --arg cmd "$cli_command" '{tool_name:"Bash", tool_input:{command:$cmd}}')
  printf '%s\n' "$payload" | bash "$0"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "block-destructive: ok"
    exit 0
  fi
  echo "blocked destructive command" >&2
  exit "$rc"
fi

extract_command() {
  local input="$1"
  local cmd=""

  if command -v jq >/dev/null 2>&1; then
    cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // .command // ""' 2>/dev/null)
  fi

  if [ -n "$cmd" ] && [ "$cmd" != "null" ]; then
    printf '%s' "$cmd"
  else
    printf '%s' "$input"
  fi
}

block() {
  local reason="$1"
  echo "[BLOCKED] $reason" >&2
  echo "List the exact target/effect and ask for explicit confirmation before running this outside the BDC." >&2
  exit 2
}

has_rm_rf() {
  printf '%s' "$1" | grep -qE '\brm[[:space:]]+(-[A-Za-z]*r[A-Za-z]*f|-[A-Za-z]*f[A-Za-z]*r|-rf|-fr)\b'
}

rm_rf_is_whitelisted() {
  printf '%s' "$1" | grep -qE "$WHITELIST"
}

is_force_push() {
  local cmd="$1"
  printf '%s' "$cmd" | grep -qE '\bgit[[:space:]]+push\b' || return 1

  printf '%s' "$cmd" | grep -qE -- '--force([^-]|$)' && return 0
  printf '%s' "$cmd" | grep -qE '(^|[[:space:]])-f([[:space:]]|$)' && return 0
  return 1
}

is_destructive_sql() {
  printf '%s' "$1" | grep -qiE '\bdrop[[:space:]]+table\b|\btruncate\b'
}

is_deploy_or_migration() {
  local cmd="$1"

  # Package-script deploy/migrate: pnpm run deploy, npm migrate, etc.
  printf '%s' "$cmd" | grep -qiE '(^|[;&|][[:space:]]*)(npm|pnpm|yarn|bun)[[:space:]]+(run[[:space:]]+)?(deploy|migrate)([[:space:]]|$)' && return 0

  # Direct lifecycle commands.
  printf '%s' "$cmd" | grep -qiE '(^|[;&|][[:space:]]*)(deploy|migrate)([[:space:]]|$)' && return 0

  # Common deploy CLIs.
  printf '%s' "$cmd" | grep -qiE '(^|[;&|][[:space:]]*)(vercel|wrangler|flyctl|railway|firebase)[[:space:]].*(^|[^[:alnum:]_])deploy([^[:alnum:]_]|$)' && return 0

  # Common migration CLIs.
  printf '%s' "$cmd" | grep -qiE '(^|[;&|][[:space:]]*)(supabase|prisma|drizzle|alembic|knex|sequelize|rails|django-admin)[[:space:]].*(migrate|migration|db[[:space:]]+push|upgrade)' && return 0
  printf '%s' "$cmd" | grep -qiE '(^|[;&|][[:space:]]*)python[[:space:]]+manage\.py[[:space:]].*(migrate|migration)' && return 0

  return 1
}

run_main() {
  local input cmd
  input=$(cat 2>/dev/null || true)
  cmd=$(extract_command "$input")

  [ -z "$cmd" ] && exit 0

  if has_rm_rf "$cmd"; then
    rm_rf_is_whitelisted "$cmd" && exit 0
    block "rm -rf on a non-whitelisted path."
  fi

  if is_force_push "$cmd"; then
    block "git push force flag detected."
  fi

  if is_destructive_sql "$cmd"; then
    block "destructive SQL detected (DROP TABLE / TRUNCATE)."
  fi

  if is_deploy_or_migration "$cmd"; then
    block "deploy or migration command detected."
  fi

  exit 0
}

cmd_self_test() {
  local pass=0 fail=0

  payload() {
    jq -nc --arg cmd "$1" '{tool_name:"Bash", tool_input:{command:$cmd}}'
  }

  expect_allow() {
    local name="$1" cmd="$2"
    if payload "$cmd" | bash "$0" >/tmp/block-destructive.out 2>&1; then
      echo "  ✓ $name"
      pass=$((pass+1))
    else
      echo "  ✗ $name"
      cat /tmp/block-destructive.out
      fail=$((fail+1))
    fi
  }

  expect_block() {
    local name="$1" cmd="$2"
    payload "$cmd" | bash "$0" >/tmp/block-destructive.out 2>&1
    local rc=$?
    if [ "$rc" -eq 2 ]; then
      echo "  ✓ $name"
      pass=$((pass+1))
    else
      echo "  ✗ $name (exit $rc)"
      cat /tmp/block-destructive.out
      fail=$((fail+1))
    fi
  }

  echo "[self-test] block-destructive.sh"
  expect_allow "plain read-only command allowed" "echo hello"
  expect_allow "whitelisted rm -rf allowed" "rm -rf node_modules"
  expect_allow "force-with-lease allowed" "git push --force-with-lease origin main"
  expect_allow "read-only deploy search allowed" "rg deploy ${BDC_HOME:-$HOME/.bdc}"
  expect_allow "echo migrate allowed" "echo migrate"

  expect_block "non-whitelisted rm -rf blocked" "rm -rf /tmp/example-documents"
  expect_block "git push --force blocked" "git push --force origin main"
  expect_block "git push -f blocked" "git push -f origin main"
  expect_block "DROP TABLE blocked" "psql -c 'drop table users'"
  expect_block "TRUNCATE blocked" "psql -c 'TRUNCATE events'"
  expect_block "package deploy blocked" "pnpm run deploy"
  expect_block "direct deploy blocked" "deploy production"
  expect_block "direct migrate blocked" "migrate up"
  expect_block "migration command blocked" "alembic upgrade head"

  rm -f /tmp/block-destructive.out

  if [ "$fail" -eq 0 ]; then
    echo "[self-test] all $pass cases passed"
    return 0
  fi
  echo "[self-test] $fail of $((pass+fail)) cases failed"
  return 1
}

case "${1:-}" in
  --self-test|self-test) cmd_self_test ;;
  *) run_main ;;
esac
