#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mock="$tmp/backfill.json"

cat > "$mock" <<'JSON'
[
  {"repo":"example/repo","pr":1,"state":"OPEN"},
  {"repo":"example/repo","pr":2,"state":"CLOSED"},
  {"repo":"example/other","pr":3,"state":"MERGED"}
]
JSON

"$ROOT/bin/bdc" pr-watch-backfill --root "$tmp" --mock-state "$mock" >/tmp/bdc-backfill.out
grep -q "registered=2" /tmp/bdc-backfill.out
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "active=2"

printf 'pr-watch-backfill: ok\n'
