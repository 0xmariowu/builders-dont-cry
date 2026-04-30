#!/usr/bin/env bash
# watch-pr-stop.sh - manually stop daemon discovery for one PR.
#
# Usage: bash scripts/watch-pr-stop.sh <repo> <pr> "<reason>"

set -uo pipefail

usage() {
  echo "usage: watch-pr-stop.sh <repo> <pr> <reason>" >&2
}

if [ "$#" -ne 3 ]; then
  usage
  exit 2
fi

REPO="$1"
PR="$2"
REASON="$3"

case "$REPO" in
  */*) ;;
  *)
    echo "watch-pr-stop: repo must be owner/name" >&2
    exit 2
    ;;
esac

case "$PR" in
  ''|*[!0-9]*)
    echo "watch-pr-stop: pr must be digits" >&2
    exit 2
    ;;
esac

STATE_DIR="${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}"
LOCK_DIR="${PR_WATCH_LOCK_DIR:-/tmp}"
PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"

slug="${REPO//\//-}"
ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)

mkdir -p "$STATE_DIR/ignored" "$(dirname "$PR_EVENTS_FILE")"

jq -nc --arg repo "$REPO" --argjson pr "$PR" --arg reason "$REASON" --arg ts "$ts" \
  '{repo:$repo, pr:$pr, reason:$reason, ts:$ts}' \
  > "$STATE_DIR/ignored/${slug}-${PR}.json"

rm -f "$STATE_DIR/active/${slug}-${PR}.meta" \
      "$STATE_DIR/fingerprints/${slug}-${PR}.fp" \
      "$STATE_DIR/last_change/${slug}-${PR}.ts" \
      "$STATE_DIR/last_change/${slug}-${PR}.stuck" \
      "$STATE_DIR/post_merge/${slug}-${PR}.json" \
      "$STATE_DIR/cooldown-${slug}-${PR}" \
      "$LOCK_DIR/watch-pr-${slug}-${PR}.lock"

emit_event() {
  local repo="$1" pr="$2" event_type="$3" payload="$4"
  local event_ts line
  event_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  line=$(jq -nc --arg ts "$event_ts" --arg repo "$repo" --argjson pr "$pr" \
    --arg type "$event_type" --arg payload "$payload" \
    '{ts:$ts, repo:$repo, pr:$pr, type:$type, payload:$payload}') || return 0
  echo "$line" >> "$PR_EVENTS_FILE"
}

emit_event "$REPO" "$PR" "watch_ignored" "manual stop: $REASON"

exit 0
