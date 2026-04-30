#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

path="$("$ROOT/bin/bdc" operation-log --root "$tmp" --risk critical --type deploy --command "deploy production" --approved)"
test -s "$path"
python3 -m json.tool "$ROOT/core/schemas/operation-event.schema.json" >/dev/null
grep -q '"risk": "critical"' "$path"

printf 'operation-event: ok\n'
