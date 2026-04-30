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

"$ROOT/bin/bdc" approval-marker write --root "$tmp" --kind maintenance --ttl-seconds 0 >/dev/null
"$ROOT/bin/bdc" maintenance --root "$tmp" >/tmp/bdc-maintenance.out
grep -q "maintenance-orchestrator: ok" /tmp/bdc-maintenance.out
test -s "$tmp/.bdc/events/maintenance.jsonl"
test ! -e "$tmp/.bdc/state/markers/maintenance.json"

printf 'maintenance-orchestrator: ok\n'
