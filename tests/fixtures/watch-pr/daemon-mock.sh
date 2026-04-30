#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mock="$tmp/mock.json"

"$ROOT/bin/bdc" watch-pr register example/repo 42 --reason fixture --root "$tmp" >/dev/null

cat > "$mock" <<'JSON'
[
  {"repo":"example/repo","pr":42,"state":"OPEN","ci":"running","review":"REVIEW_REQUIRED","merge_state":"BLOCKED"}
]
JSON

"$ROOT/bin/bdc" watch-pr daemon --once --mock-state "$mock" --root "$tmp" >/dev/null
out="$("$ROOT/bin/bdc" watch-pr flush --root "$tmp")"
printf '%s\n' "$out" | grep -q "\\[watching\\]"
printf '%s\n' "$out" | grep -q "\\[in_progress\\].*ci_running"

"$ROOT/bin/bdc" watch-pr daemon --once --mock-state "$mock" --root "$tmp" >/dev/null
"$ROOT/bin/bdc" watch-pr flush --root "$tmp" | grep -q "no new events"

cat > "$mock" <<'JSON'
[
  {"repo":"example/repo","pr":42,"state":"OPEN","ci":"failure","ci_failed_names":["lint"],"review":"APPROVED","merge_state":"BLOCKED"}
]
JSON

"$ROOT/bin/bdc" watch-pr daemon --once --mock-state "$mock" --auto-remediate --dry-run --root "$tmp" >/dev/null
out="$("$ROOT/bin/bdc" watch-pr flush --root "$tmp")"
printf '%s\n' "$out" | grep -q "\\[human_action_required\\].*ci_failed"
printf '%s\n' "$out" | grep -q "\\[auto_handling\\].*auto_ci_fix_dry_run"

cat > "$mock" <<'JSON'
[
  {"repo":"example/repo","pr":42,"state":"MERGED","merge_sha":"abc123","merged_at":"2026-04-30T00:00:00Z","post_merge":"pass","post_merge_payload":"main CI passed"}
]
JSON

"$ROOT/bin/bdc" watch-pr daemon --once --mock-state "$mock" --root "$tmp" >/dev/null
out="$("$ROOT/bin/bdc" watch-pr flush --root "$tmp")"
printf '%s\n' "$out" | grep -q "\\[done\\].*merged"
printf '%s\n' "$out" | grep -q "\\[done\\].*post_merge_pass"
test -s "$tmp/.bdc/watch-pr-state/post_merge/example-repo-42.json"
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "active=0"

printf 'pr-watch-daemon-mock: ok\n'
