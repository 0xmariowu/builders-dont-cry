#!/usr/bin/env bash
# session-start-backfill-watch.sh — SessionStart hook (treatment for BUG 2)
#
# auto-watch-on-push.sh only fires for `git push` / `gh pr create` invoked
# through Claude Code's Bash tool. Pushes from a separate terminal, codex,
# or any out-of-band tool slip past it — the PR exists on GitHub but
# never gets a watcher. Discovered 2026-04-26 with ExampleSearch#421 / #419.
#
# This hook runs once per session: scans the active repos for the user's
# OPEN PRs, and spawns watch-pr-loop.sh for any PR that has no live
# watcher (no lockfile, or lockfile points to a dead PID).
#
# Cheap path: 1 `gh pr list` call per repo (~4 calls, < 1s total). Skips
# silently if gh is unauthenticated or watch-pr-loop.sh is missing.

set -uo pipefail
unset GITHUB_TOKEN || true

REPOS="${PR_AUTOMATION_REPOS:-}"
GH_USER="${PR_AUTOMATION_GH_USER:-github-user}"
REGISTER_SCRIPT="${PR_WATCH_REGISTER_SCRIPT:-${BDC_HOME:-$HOME/.bdc}/scripts/watch-pr-register.sh}"
PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"

is_ignored() {
  # args: repo pr
  local repo="$1" pr="$2" slug
  slug="${repo//\//-}"
  [ -f "${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}/ignored/${slug}-${pr}.json" ]
}

command -v gh >/dev/null 2>&1 || exit 0
command -v jq >/dev/null 2>&1 || exit 0

emit_event() {
  local repo="$1" pr="$2" event_type="$3" payload="$4"
  local ts line
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  line=$(jq -nc --arg ts "$ts" --arg repo "$repo" --argjson pr "$pr" \
    --arg type "$event_type" --arg payload "$payload" \
    '{ts:$ts, repo:$repo, pr:$pr, type:$type, payload:$payload}') || return 0
  mkdir -p "$(dirname "$PR_EVENTS_FILE")" 2>/dev/null || true
  echo "$line" >> "$PR_EVENTS_FILE"
}

# v7: register into the single-process daemon. Daemon will sweep on its
# next tick and create the per-PR lock itself.
registered=0
for repo in $REPOS; do
  prs=$(gh pr list --repo "$repo" --author "$GH_USER" --state open \
        --json number -q '.[].number' 2>/dev/null) || continue
  [ -z "$prs" ] && continue
  for pr in $prs; do
    [ -z "$pr" ] && continue
    is_ignored "$repo" "$pr" && continue
    if [ -x "$REGISTER_SCRIPT" ]; then
      bash "$REGISTER_SCRIPT" "$repo" "$pr" "session-start backfill" >/dev/null 2>&1 || continue
      emit_event "$repo" "$pr" "backfill_watch_register" "session-start backfill registered with daemon"
      registered=$((registered + 1))
    fi
  done
done

if [ "$registered" -gt 0 ]; then
  echo "📡 SessionStart: registered ${registered} PR(s) with watch daemon"
fi

exit 0
