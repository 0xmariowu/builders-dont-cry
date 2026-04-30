#!/usr/bin/env bash
# auto-watch-on-push.sh — PostToolUse hook for Bash (v5)
#
# v5 change: hook self-starts pr-watch-loop via nohup. No longer emits hint
# text for the AI to read — that v4 link was fragile (PR could merge before
# AI saw the hint, session could end before watch completed).
#
# Lockfile at /tmp/watch-pr-<repo-slashes-to-dashes>-<pr>.lock prevents
# duplicate watch processes when the same PR is pushed multiple times.
#
# stdin: Claude Code hook JSON (.tool_input.command, .tool_input.cwd, .tool_response.output)
# stdout: empty (v5 is silent — was hint text in v4)
# exit:   always 0 (don't block tool execution)

set -uo pipefail
unset GITHUB_TOKEN || true

PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"

# emit_skip — log why this push/pr-create did NOT spawn a watcher.
# Critical for debugging BUG 2: silent fall-through here was invisible
# until 2026-04-26 when 419/421 went un-watched and nobody knew why.
# Args: reason
emit_skip() {
  local reason="$1"
  local r="${repo:-unknown}"
  local p="${pr_number:-0}"
  command -v jq >/dev/null 2>&1 || return 0
  local ts line
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  line=$(jq -nc --arg ts "$ts" --arg repo "$r" --argjson pr "${p:-0}" \
    --arg type "watch_skip" --arg payload "$reason" \
    '{ts:$ts, repo:$repo, pr:$pr, type:$type, payload:$payload}') || return 0
  mkdir -p "$(dirname "$PR_EVENTS_FILE")" 2>/dev/null || true
  echo "$line" >> "$PR_EVENTS_FILE"
}

input=$(cat)
command=$(echo "$input" | jq -r '.tool_input.command // ""' 2>/dev/null)
cwd=$(echo "$input" | jq -r '.tool_input.cwd // ""' 2>/dev/null)
output=$(echo "$input" | jq -r '.tool_response.output // ""' 2>/dev/null)

# Empty command / not-our-trigger / dry-run are normal hook fan-out
# from every Bash call — no event needed (would be 99% noise).
[ -z "$command" ] && exit 0

if echo "$command" | grep -qE '^[[:space:]]*git[[:space:]]+push'; then
  trigger="push"
elif echo "$command" | grep -qE '(^|\s)gh[[:space:]]+pr[[:space:]]+create'; then
  trigger="pr-create"
else
  exit 0
fi

if echo "$command" | grep -qE -- '(--dry-run|--help|-h\b)'; then
  exit 0
fi

# From here on, the command IS a real push / pr-create — silent failures
# are bugs (the user expects a watcher to start). Emit watch_skip events
# so absent-watcher cases become traceable.

cd_target="${cwd:-$PWD}"
[ -d "$cd_target" ] || cd_target="$PWD"
if ! cd "$cd_target" 2>/dev/null; then
  emit_skip "cd '$cd_target' failed for $trigger"
  exit 0
fi

repo=$(gh repo view --json nameWithOwner -q '.nameWithOwner' 2>/dev/null)
if [ -z "$repo" ]; then
  emit_skip "gh repo view returned empty in cwd=$cd_target (gh auth? not a github repo?)"
  exit 0
fi

pr_number=""

if [ "$trigger" = "pr-create" ] && [ -n "$output" ]; then
  pr_number=$(echo "$output" | grep -oE 'https://github\.com/[^/]+/[^/]+/pull/[0-9]+' | head -1 | grep -oE '[0-9]+$')
fi

if [ -z "$pr_number" ]; then
  branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
  if [ -n "$branch" ] && [ "$branch" != "HEAD" ]; then
    pr_number=$(gh pr list --repo "$repo" --head "$branch" --state open \
                  --json number -q '.[0].number' 2>/dev/null)
  fi
fi

# Filter out empty / "null" (gh -q on empty array prints "null")
if [ -z "$pr_number" ] || [ "$pr_number" = "null" ]; then
  branch_label="${branch:-unknown}"
  emit_skip "no open PR for branch=$branch_label after $trigger (push to a branch with no PR yet?). SessionStart backfill will pick it up."
  exit 0
fi

# v7: register PR with the single-process daemon. The daemon picks it
# up on its next tick and writes the per-PR lockfile itself (its own pid).
# Falls back to legacy v5 per-PR `pr-watch-loop.sh` if register script
# missing — keeps old behavior available during rollback.
register="${PR_WATCH_REGISTER_SCRIPT:-${BDC_HOME:-$HOME/.bdc}/scripts/pr-watch-register.sh}"
if [ -x "$register" ]; then
  bash "$register" "$repo" "$pr_number" "$trigger" >/dev/null 2>&1 || true
  exit 0
fi

# Fallback: legacy v5 per-PR watcher
lockfile="/tmp/watch-pr-${repo//\//-}-${pr_number}.lock"
if [ -f "$lockfile" ]; then
  existing_pid=$(cat "$lockfile" 2>/dev/null)
  if [ -n "$existing_pid" ] && kill -0 "$existing_pid" 2>/dev/null; then
    exit 0
  fi
  rm -f "$lockfile"
fi
watch_script="${PR_WATCH_LOOP_SCRIPT:-${BDC_HOME:-$HOME/.bdc}/scripts/pr-watch-loop.sh}"
nohup bash "$watch_script" "$repo" "$pr_number" >/dev/null 2>&1 &
watch_pid=$!
disown 2>/dev/null || true
echo "$watch_pid" > "$lockfile"

exit 0
