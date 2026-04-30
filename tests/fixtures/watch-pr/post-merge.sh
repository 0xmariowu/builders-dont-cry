#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mock="$tmp/mock.json"

"$ROOT/bin/bdc" watch-pr register example/repo 42 --root "$tmp" >/dev/null

cat > "$mock" <<'JSON'
[
  {"repo":"example/repo","pr":42,"state":"MERGED","merge_sha":"abc123","merged_at":"2026-04-30T00:00:00Z"}
]
JSON

"$ROOT/bin/bdc" watch-pr daemon --once --mock-state "$mock" --root "$tmp" >/dev/null
test -s "$tmp/.bdc/watch-pr-state/post_merge/example-repo-42.json"
grep -q '"status": "pending"' "$tmp/.bdc/watch-pr-state/post_merge/example-repo-42.json"

"$ROOT/bin/bdc" watch-pr post-merge example/repo 42 --status pass --payload "main passed" --merge-sha abc123 --root "$tmp" >/dev/null
grep -q '"status": "pass"' "$tmp/.bdc/watch-pr-state/post_merge/example-repo-42.json"
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pr-events-flush | grep -q "main CI"

printf 'pr-post-merge-watch: ok\n'
