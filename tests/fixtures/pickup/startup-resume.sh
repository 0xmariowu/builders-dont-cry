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

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Startup Resume" --next "Pick up deliberately" >/dev/null

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" startup-resume --root "$tmp" --human >/tmp/bdc-startup-human.out
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" startup-resume --root "$tmp" >/tmp/bdc-startup-ai.out
grep -q "Startup Resume" /tmp/bdc-startup-human.out
grep -q "handoff" /tmp/bdc-startup-ai.out
if grep -q "## Last session brief" /tmp/bdc-startup-human.out; then
  printf 'startup-resume: should not auto-load handoff content\n' >&2
  exit 1
fi

printf 'startup-resume: ok\n'
