#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" pr-webhook --root "$tmp" --repo example/repo --pr 42 --event synchronize >/tmp/bdc-webhook.out
grep -q "dirty example/repo#42" /tmp/bdc-webhook.out
test -s "$tmp/.bdc/state/pr-watch/webhooks/dirty.jsonl"
"$ROOT/bin/bdc" pr-events-flush --root "$tmp" | grep -q "webhook_dirty"

printf 'pr-webhook-server: ok\n'
