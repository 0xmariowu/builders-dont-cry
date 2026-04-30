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

"$ROOT/bin/bdc" approval-marker write --root "$tmp" --kind ship >/tmp/bdc-marker-path.out
"$ROOT/bin/bdc" approval-marker check --root "$tmp" --kind ship >/tmp/bdc-marker-check.out
grep -q "approval-marker: ok ship" /tmp/bdc-marker-check.out

printf 'change\n' >> "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Move head" >/dev/null

if "$ROOT/bin/bdc" approval-marker check --root "$tmp" --kind ship >/tmp/bdc-marker-stale.out 2>/tmp/bdc-marker-stale.err; then
  printf 'marker: expected stale HEAD marker to fail\n' >&2
  exit 1
fi
grep -q "HEAD does not match" /tmp/bdc-marker-stale.err

printf 'approval-marker: ok\n'
