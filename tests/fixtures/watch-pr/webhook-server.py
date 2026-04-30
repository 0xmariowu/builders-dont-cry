#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
pid=""
cleanup() {
  [ -n "$pid" ] && kill "$pid" >/dev/null 2>&1 || true
  [ -n "$pid" ] && wait "$pid" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

port=$((19000 + ($$ % 1000)))
secret="fixture-secret"

PR_WEBHOOK_SECRET="$secret" \
PR_WATCH_DIRTY_FILE="$tmp/.bdc/watch-pr-dirty.jsonl" \
PR_WEBHOOK_SEEN_FILE="$tmp/.bdc/pr-webhook-deliveries.jsonl" \
PR_WATCH_REGISTER_SCRIPT="$ROOT/core/scripts/pr-watch-register.sh" \
PR_WATCH_VALIDATE_REMOTE=0 \
PR_WATCH_STATE_DIR="$tmp/.bdc/watch-pr-state" \
BDC_HOME="$tmp/.bdc" \
  "$ROOT/bin/bdc" pr-webhook --host 127.0.0.1 --port "$port" >/tmp/bdc-webhook.out 2>/tmp/bdc-webhook.err &
pid=$!

for _ in $(seq 1 50); do
  grep -q "listening" /tmp/bdc-webhook.out && break
  sleep 0.1
done
grep -q "listening" /tmp/bdc-webhook.out

python3 - "$port" "$secret" <<'PY'
import hashlib
import hmac
import json
import sys
import urllib.request

port = int(sys.argv[1])
secret = sys.argv[2].encode()
body = json.dumps({
    "action": "synchronize",
    "repository": {"full_name": "example/repo"},
    "pull_request": {"number": 42},
}).encode()
sig = "sha256=" + hmac.new(secret, body, hashlib.sha256).hexdigest()
request = urllib.request.Request(
    f"http://127.0.0.1:{port}/github/webhook",
    data=body,
    method="POST",
    headers={
        "Content-Type": "application/json",
        "X-Hub-Signature-256": sig,
        "X-GitHub-Event": "pull_request",
        "X-GitHub-Delivery": "fixture-delivery-1",
    },
)
with urllib.request.urlopen(request, timeout=5) as response:
    if response.status != 202:
        raise SystemExit(f"unexpected status {response.status}")
PY

test -s "$tmp/.bdc/watch-pr-dirty.jsonl"
grep -q '"repo": "example/repo"' "$tmp/.bdc/watch-pr-dirty.jsonl"
grep -q '"pr": 42' "$tmp/.bdc/watch-pr-dirty.jsonl"
test -s "$tmp/.bdc/watch-pr-state/active/example-repo-42.meta"

printf 'pr-webhook-server: ok\n'
