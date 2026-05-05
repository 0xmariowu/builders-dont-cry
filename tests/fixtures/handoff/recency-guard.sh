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

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Recency Guard" >/dev/null

if BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Recency Guard" >/tmp/bdc-recency.out 2>/tmp/bdc-recency.err; then
  printf 'recency-guard: expected overwrite to fail\n' >&2
  exit 1
fi
grep -q "recency guard" /tmp/bdc-recency.err

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Recency Guard" --force >/dev/null

printf 'handoff-recency-guard: ok\n'
