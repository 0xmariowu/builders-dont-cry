#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
pr-webhook-setup.sh --repo <owner/name> --url <https-url> [--apply --confirm-user]

Requires PR_WEBHOOK_SECRET in the environment. The secret is never printed.
USAGE
}

repo=""
url=""
apply=0
confirm=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo) repo="$2"; shift 2 ;;
    --url) url="$2"; shift 2 ;;
    --apply) apply=1; shift ;;
    --confirm-user) confirm=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'pr-webhook-setup: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$repo" ] || [ -z "$url" ]; then
  usage >&2
  exit 3
fi
if [ -z "${PR_WEBHOOK_SECRET:-}" ]; then
  printf 'pr-webhook-setup: PR_WEBHOOK_SECRET is required\n' >&2
  exit 2
fi
case "$url" in
  https://*) ;;
  *) printf 'pr-webhook-setup: --url must start with https://\n' >&2; exit 2 ;;
esac

events='["pull_request","pull_request_review","pull_request_review_comment","pull_request_review_thread","check_run","check_suite","workflow_run","issue_comment","push"]'

if [ "$apply" = "0" ]; then
  printf 'pr-webhook-setup: dry-run repo=%s url=%s events=%s\n' "$repo" "$url" "$events"
  printf 'pr-webhook-setup: re-run with --apply --confirm-user to create the hook\n'
  exit 0
fi

if [ "$confirm" = "0" ]; then
  printf 'pr-webhook-setup: apply requires --confirm-user\n' >&2
  exit 2
fi
if ! command -v gh >/dev/null 2>&1; then
  printf 'pr-webhook-setup: gh is required for --apply\n' >&2
  exit 2
fi

existing="$(gh api "repos/$repo/hooks" --jq ".[] | select(.config.url == \"$url\") | .id" 2>/dev/null || true)"
if [ -n "$existing" ]; then
  printf 'pr-webhook-setup: hook already exists id=%s\n' "$existing"
  exit 0
fi

body="$(mktemp)"
trap 'rm -f "$body"' EXIT
python3 - "$url" "$PR_WEBHOOK_SECRET" "$body" <<'PY'
import json
import sys
from pathlib import Path

url, secret, path = sys.argv[1:4]
events = [
    "pull_request",
    "pull_request_review",
    "pull_request_review_comment",
    "pull_request_review_thread",
    "check_run",
    "check_suite",
    "workflow_run",
    "issue_comment",
    "push",
]
payload = {
    "name": "web",
    "active": True,
    "events": events,
    "config": {
        "url": url,
        "content_type": "json",
        "secret": secret,
        "insecure_ssl": "0",
    },
}
Path(path).write_text(json.dumps(payload), encoding="utf-8")
PY

id="$(gh api "repos/$repo/hooks" -X POST --input "$body" --jq '.id')"
printf 'pr-webhook-setup: created hook id=%s\n' "$id"
