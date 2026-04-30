#!/usr/bin/env bash
# pr-watch-unignore.sh - allow daemon discovery for one manually stopped PR.
#
# Usage: bash scripts/pr-watch-unignore.sh <repo> <pr>

set -uo pipefail

usage() {
  echo "usage: pr-watch-unignore.sh <repo> <pr>" >&2
}

if [ "$#" -ne 2 ]; then
  usage
  exit 2
fi

REPO="$1"
PR="$2"

case "$REPO" in
  */*) ;;
  *)
    echo "pr-watch-unignore: repo must be owner/name" >&2
    exit 2
    ;;
esac

case "$PR" in
  ''|*[!0-9]*)
    echo "pr-watch-unignore: pr must be digits" >&2
    exit 2
    ;;
esac

STATE_DIR="${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}"
PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"
REGISTER_SCRIPT="${PR_WATCH_REGISTER_SCRIPT:-$(dirname "$0")/pr-watch-register.sh}"
slug="${REPO//\//-}"
ignored="$STATE_DIR/ignored/${slug}-${PR}.json"

[ -f "$ignored" ] || exit 0

rm -f "$ignored"

mkdir -p "$(dirname "$PR_EVENTS_FILE")"

emit_event() {
  local repo="$1" pr="$2" event_type="$3" payload="$4"
  local event_ts line
  event_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  line=$(jq -nc --arg ts "$event_ts" --arg repo "$repo" --argjson pr "$pr" \
    --arg type "$event_type" --arg payload "$payload" \
    '{ts:$ts, repo:$repo, pr:$pr, type:$type, payload:$payload}') || return 0
  echo "$line" >> "$PR_EVENTS_FILE"
}

emit_event "$REPO" "$PR" "watch_unignored" "manually unignored"

if [ -x "$REGISTER_SCRIPT" ]; then
  PR_WATCH_FORCE_REGISTER=1 bash "$REGISTER_SCRIPT" "$REPO" "$PR" "manual unignore"
fi

exit 0
