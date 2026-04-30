#!/usr/bin/env bash
# setup-webhooks.sh — install repo webhooks for the four active repos.
#
# DEFAULT: --dry-run. Use --apply to actually create the webhooks.
#
# Required env (no defaults — refuse to run without them):
#   PR_WEBHOOK_URL     full HTTPS URL where deliveries land, e.g.
#                      https://yourname.tail-scale.ts.net/github/webhook
#   PR_WEBHOOK_SECRET  shared secret, must match the one the server
#                      reads from PR_WEBHOOK_SECRET. Never printed.
#
# Reads repo list from $PR_AUTOMATION_REPOS (defaults to four active).
#
# Subscribes to the minimum set of events the server cares about. We
# do NOT subscribe to "*" — keep noise (and disk) low.

set -euo pipefail
unset GITHUB_TOKEN || true

REPOS="${PR_AUTOMATION_REPOS:-}"
MODE="${1:---dry-run}"

if [ "$MODE" != "--apply" ] && [ "$MODE" != "--dry-run" ]; then
  echo "Usage: $0 [--dry-run | --apply]"; exit 1
fi

if [ -z "${PR_WEBHOOK_URL:-}" ]; then
  echo "error: PR_WEBHOOK_URL env var is required" >&2; exit 2
fi
if [ -z "${PR_WEBHOOK_SECRET:-}" ]; then
  echo "error: PR_WEBHOOK_SECRET env var is required" >&2; exit 2
fi
case "$PR_WEBHOOK_URL" in
  https://*) : ;;
  *) echo "error: PR_WEBHOOK_URL must use https://" >&2; exit 2 ;;
esac

EVENTS='["pull_request","pull_request_review","pull_request_review_comment","pull_request_review_thread","check_run","check_suite","workflow_run","issue_comment","push"]'

for repo in $REPOS; do
  echo "── $repo"
  if [ "$MODE" = "--dry-run" ]; then
    echo "  would POST hook: url=$PR_WEBHOOK_URL events=$EVENTS active=true"
    continue
  fi

  # Idempotent: skip if a hook with the same URL already exists
  existing=$(gh api "repos/$repo/hooks" --jq \
    ".[] | select(.config.url == \"$PR_WEBHOOK_URL\") | .id" 2>/dev/null || true)
  if [ -n "$existing" ]; then
    echo "  hook id=$existing already exists, skipping"
    continue
  fi

  body=$(jq -nc --arg url "$PR_WEBHOOK_URL" --arg secret "$PR_WEBHOOK_SECRET" --argjson events "$EVENTS" \
    '{name:"web", active:true, events:$events, config:{url:$url, content_type:"json", secret:$secret, insecure_ssl:"0"}}')

  if id=$(gh api "repos/$repo/hooks" -X POST --input - --jq '.id' <<<"$body" 2>&1); then
    echo "  created hook id=$id"
  else
    echo "  failed: $id" >&2
  fi
done

if [ "$MODE" = "--dry-run" ]; then
  echo
  echo "Re-run with --apply to actually create hooks."
fi
