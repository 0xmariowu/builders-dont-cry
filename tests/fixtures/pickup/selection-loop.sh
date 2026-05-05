#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Pickup Fixture" --next "Resume fixture" >/dev/null

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pickup --list --human --root "$tmp" | grep -q "Pickup Fixture"
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pickup --hint --ai --root "$tmp" | grep -q "handoff"
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pickup --mapping --root "$tmp" | grep -q '"id": "1"'
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pickup --load 1 --root "$tmp" | grep -q "kind: handoff"
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pickup --list --human --root "$tmp" --filter Pickup | grep -q "Pickup Fixture"

if BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pickup --load 2 --root "$tmp" >/tmp/bdc-pickup.out 2>/tmp/bdc-pickup.err; then
  echo "pickup-selection-loop: expected missing id failure" >&2
  exit 1
fi

echo "pickup-selection-loop: ok"
