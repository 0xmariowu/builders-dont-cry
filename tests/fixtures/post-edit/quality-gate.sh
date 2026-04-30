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

printf 'bad whitespace \n' >> "$tmp/README.md"
if "$ROOT/bin/bdc" post-edit --root "$tmp" >/tmp/bdc-post-edit-bad.out 2>/tmp/bdc-post-edit-bad.err; then
  printf 'post-edit-quality-gate: expected git diff --check to fail\n' >&2
  exit 1
fi
grep -q "failed: git diff --check" /tmp/bdc-post-edit-bad.err

printf 'good whitespace\n' > "$tmp/README.md"
"$ROOT/bin/bdc" post-edit --root "$tmp" --command "test -f README.md" >/tmp/bdc-post-edit-ok.out
grep -q "post-edit-quality-gate: ok" /tmp/bdc-post-edit-ok.out
test -s "$tmp/.bdc/evidence/post-edit.jsonl"

if "$ROOT/bin/bdc" post-edit --root "$tmp" --command "false" >/tmp/bdc-post-edit-false.out 2>/tmp/bdc-post-edit-false.err; then
  printf 'post-edit-quality-gate: expected configured command to fail\n' >&2
  exit 1
fi

printf 'post-edit-quality-gate: ok\n'
