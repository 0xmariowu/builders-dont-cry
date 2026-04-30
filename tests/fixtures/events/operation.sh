#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

export OPERATIONS_LOG="$tmp/operations.log"

bash "$ROOT/core/scripts/operation-log.sh" "deploy production" "$tmp"
test -s "$OPERATIONS_LOG"
grep -q "deploy production" "$OPERATIONS_LOG"
grep -q "$tmp" "$OPERATIONS_LOG"

> "$OPERATIONS_LOG"
bash "$ROOT/core/scripts/operation-log.sh" "git push --force-with-lease origin main" "$tmp"
test ! -s "$OPERATIONS_LOG"

python3 -m json.tool "$ROOT/core/schemas/operation-event.schema.json" >/dev/null

printf 'operation-event: ok\n'
