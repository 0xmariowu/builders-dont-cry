#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

if "$ROOT/bin/bdc" pr-webhook-setup --repo example/repo --url https://example.com/hook >/tmp/bdc-webhook-setup.out 2>/tmp/bdc-webhook-setup.err; then
  printf 'webhook-setup: missing secret should fail\n' >&2
  exit 1
fi
grep -q "PR_WEBHOOK_SECRET is required" /tmp/bdc-webhook-setup.err

PR_WEBHOOK_SECRET="fixture-secret" "$ROOT/bin/bdc" pr-webhook-setup --repo example/repo --url https://example.com/hook >/tmp/bdc-webhook-setup-dry.out
grep -q "dry-run" /tmp/bdc-webhook-setup-dry.out
grep -q "example/repo" /tmp/bdc-webhook-setup-dry.out
if grep -q "fixture-secret" /tmp/bdc-webhook-setup-dry.out; then
  printf 'webhook-setup: dry-run printed secret\n' >&2
  exit 1
fi

printf 'webhook-setup: ok\n'
