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

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" handoff write --root "$tmp" --topic "Initial Anchor" --force >/dev/null

printf 'committed\n' > "$tmp/committed.txt"
git -C "$tmp" add committed.txt
git -C "$tmp" commit -m "Committed after anchor" >/dev/null
printf 'staged\n' > "$tmp/staged.txt"
git -C "$tmp" add staged.txt
printf 'unstaged\n' >> "$tmp/README.md"
printf 'untracked\n' > "$tmp/untracked.txt"

"$ROOT/bin/bdc" handoff-diff --root "$tmp" > "$tmp/diff.json"
grep -q "Committed after anchor" "$tmp/diff.json"
grep -q "staged.txt" "$tmp/diff.json"
grep -q "README.md" "$tmp/diff.json"
grep -q "untracked.txt" "$tmp/diff.json"

printf 'handoff-diff-anchor: ok\n'
