#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null
printf 'changed\n' >> "$tmp/README.md"
printf 'new\n' > "$tmp/new.txt"

handoff="$(BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Fixture Handoff" --next "Continue fixture")"

test -f "$handoff"
case "$handoff" in
  "$tmp/.bdc/handoff/"*) ;;
  *) echo "handoff-identity-stamp: expected BDC_HOME/handoff path, got $handoff" >&2; exit 1 ;;
esac
grep -q "kind: handoff" "$handoff"
grep -q "Fixture Handoff" "$handoff"
grep -q "key_decisions:" "$handoff"
grep -q "discoveries:" "$handoff"
grep -q "new.txt (untracked)" "$handoff"
grep -q "README.md" "$handoff"

if BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Fixture Handoff" --next "Overwrite" >/tmp/bdc-handoff.out 2>/tmp/bdc-handoff.err; then
  echo "handoff-identity-stamp: expected recency guard failure" >&2
  exit 1
fi

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Fixture Handoff" --next "Forced" --force >/dev/null

echo "handoff-identity-stamp: ok"
