#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
git -C "$tmp" config user.email "bdc@example.com"
git -C "$tmp" config user.name "BDC Test"
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

"$ROOT/bin/bdc" dispatch session-start --root "$tmp" --session session-a >/tmp/bdc-dispatch-start.out
grep -q "session-registry: started session-a" /tmp/bdc-dispatch-start.out
grep -q "maintenance-orchestrator: ok" /tmp/bdc-dispatch-start.out
test -s "$tmp/.bdc/events/maintenance.jsonl"

"$ROOT/bin/bdc" watch-pr event example/repo 7 --type ci_running --payload "CI running" --root "$tmp" >/dev/null
"$ROOT/bin/bdc" dispatch prompt --root "$tmp" >/tmp/bdc-dispatch-prompt.out
grep -q "since last prompt" /tmp/bdc-dispatch-prompt.out

"$ROOT/bin/bdc" dispatch session-end --root "$tmp" --session session-a >/tmp/bdc-dispatch-end.out
grep -q "session-registry: ended session-a" /tmp/bdc-dispatch-end.out

printf 'session-lifecycle: ok\n'
