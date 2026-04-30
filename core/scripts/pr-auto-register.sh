#!/usr/bin/env bash
# watch-pr-register.sh — register a PR for the daemon to watch.
#
# Idempotent. Safe to call repeatedly from hooks. Writes a meta file to
# $PR_WATCH_STATE_DIR/active/<slug>-<pr>.meta and ensures the daemon is
# running. Daemon discovers the PR on its next tick.
#
# Usage: bash watch-pr-register.sh <repo> <pr> <reason>

set -uo pipefail

is_ignored() {
  # args: repo pr
  local repo="$1" pr="$2" slug
  slug="${repo//\//-}"
  [ -f "${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}/ignored/${slug}-${pr}.json" ]
}

REPO="${1:?usage: watch-pr-register.sh <repo> <pr> <reason>}"
PR="${2:?usage: watch-pr-register.sh <repo> <pr> <reason>}"
REASON="${3:-unspecified}"

STATE_DIR="${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}"
ENSURE_SCRIPT="${PR_WATCH_ENSURE_DAEMON:-$(dirname "$0")/watch-pr-ensure-daemon.sh}"
VALIDATE_REMOTE="${PR_WATCH_VALIDATE_REMOTE:-1}"

validate_pr_number() {
  case "$PR" in
    ''|*[!0-9]*)
      echo "watch-pr-register: PR number must be numeric, got: $PR" >&2
      return 2
      ;;
  esac
}

validate_remote_pr() {
  [ "$VALIDATE_REMOTE" = "0" ] && return 0
  if ! command -v gh >/dev/null 2>&1; then
    echo "watch-pr-register: gh not found; cannot validate ${REPO}#${PR}" >&2
    return 2
  fi

  local got
  if ! got=$(gh pr view "$PR" --repo "$REPO" --json number --jq '.number' 2>/dev/null); then
    echo "watch-pr-register: PR not found or inaccessible: ${REPO}#${PR}" >&2
    return 4
  fi
  if [ "$got" != "$PR" ]; then
    echo "watch-pr-register: PR validation mismatch for ${REPO}#${PR} (gh returned ${got:-empty})" >&2
    return 4
  fi
}

validate_pr_number || exit $?

if is_ignored "$REPO" "$PR" && [ "${PR_WATCH_FORCE_REGISTER:-}" != "1" ]; then
  exit 0
fi

validate_remote_pr || exit $?

mkdir -p "$STATE_DIR/active"
slug="${REPO//\//-}"
meta="$STATE_DIR/active/${slug}-${PR}.meta"

if [ ! -f "$meta" ]; then
  jq -nc --arg repo "$REPO" --argjson pr "$PR" \
    --arg first_seen "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg reason "$REASON" \
    '{repo:$repo, pr:$pr, first_seen:$first_seen, reason:$reason}' \
    > "$meta"
fi

[ -x "$ENSURE_SCRIPT" ] && bash "$ENSURE_SCRIPT" >/dev/null 2>&1 || true

exit 0
