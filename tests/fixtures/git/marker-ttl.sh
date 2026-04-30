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

"$ROOT/bin/bdc" approval-marker write --root "$tmp" --kind review --ttl-seconds 0 >/dev/null
"$ROOT/bin/bdc" marker-cleanup --root "$tmp" >/tmp/bdc-marker-cleanup.out
grep -q "marker-cleanup: ok removed=1" /tmp/bdc-marker-cleanup.out
test ! -e "$tmp/.bdc/state/markers/review.json"

printf 'marker-cleanup: ok\n'
