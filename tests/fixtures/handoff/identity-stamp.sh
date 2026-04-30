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

handoff="$("$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Fixture Handoff" --next "Continue fixture")"

test -f "$handoff"
grep -q "kind: handoff" "$handoff"
grep -q "Fixture Handoff" "$handoff"
grep -q "new.txt (untracked)" "$handoff"
grep -q "README.md" "$handoff"

if "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Fixture Handoff" --next "Overwrite" >/tmp/bdc-handoff.out 2>/tmp/bdc-handoff.err; then
  echo "handoff-identity-stamp: expected recency guard failure" >&2
  exit 1
fi

"$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Fixture Handoff" --next "Forced" --force >/dev/null

echo "handoff-identity-stamp: ok"
