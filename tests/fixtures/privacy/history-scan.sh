#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
git -C "$tmp" config user.email "bdc@example.com"
git -C "$tmp" config user.name "BDC Test"
printf '%s_API_KEY=secret\n' PUBLIC > "$tmp/secret.txt"
git -C "$tmp" add secret.txt
git -C "$tmp" commit -m "Add secret" >/dev/null
rm "$tmp/secret.txt"
printf 'clean\n' > "$tmp/README.md"
git -C "$tmp" add -A
git -C "$tmp" commit -m "Remove secret" >/dev/null

if "$ROOT/tests/git-history-scan.sh" --repo "$tmp" >/tmp/bdc-history-bad.out 2>/tmp/bdc-history-bad.err; then
  printf 'history-scan: expected history-only secret to fail\n' >&2
  exit 1
fi
grep -q "content found in history" /tmp/bdc-history-bad.err

clean="$tmp/clean"
mkdir "$clean"
git -C "$clean" init >/dev/null
git -C "$clean" config user.email "bdc@example.com"
git -C "$clean" config user.name "BDC Test"
printf 'clean\n' > "$clean/README.md"
git -C "$clean" add README.md
git -C "$clean" commit -m "Clean" >/dev/null
"$ROOT/tests/git-history-scan.sh" --repo "$clean" >/tmp/bdc-history-ok.out
grep -q "git-history-scan: ok" /tmp/bdc-history-ok.out

printf 'history-scan: ok\n'
