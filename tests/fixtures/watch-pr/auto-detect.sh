#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init -q
git -C "$tmp" config user.email bdc@example.com
git -C "$tmp" config user.name "BDC Test"
touch "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -q -m init

"$ROOT/core/scripts/pr-watch-auto-detect.sh" --root "$tmp" --command "git push origin HEAD" >/tmp/bdc-pr-auto-detect.out
test -f "$tmp/.bdc/events/pr-events.jsonl"
grep -q "watch_skip" "$tmp/.bdc/events/pr-events.jsonl"

printf 'pr-watch-auto-detect: ok\n'
