#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

"$ROOT/bin/bdc" verify --root "$tmp" --evidence "fixture evidence" --next "ship" >/tmp/bdc-verify.out
"$ROOT/bin/bdc" ship --root "$tmp" | grep -q "GO:"

printf 'changed\n' >> "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Move head after verify" >/dev/null

if "$ROOT/bin/bdc" ship --root "$tmp" >/tmp/bdc-ship.out 2>/tmp/bdc-ship.err; then
  echo "verify-freshness: expected stale verdict NO-GO" >&2
  exit 1
fi

grep -q "stale" /tmp/bdc-ship.out

"$ROOT/bin/bdc" verify --root "$tmp" --verdict REQUEST_CHANGES --risk "fixture blocker" >/tmp/bdc-verify-block.out
if "$ROOT/bin/bdc" ship --root "$tmp" >/tmp/bdc-ship-block.out 2>/tmp/bdc-ship-block.err; then
  echo "verify-freshness: expected REQUEST_CHANGES NO-GO" >&2
  exit 1
fi
grep -q "REQUEST_CHANGES" /tmp/bdc-ship-block.out

echo "verify-freshness: ok"
