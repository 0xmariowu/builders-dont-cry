#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" pr-auto-register --root "$tmp" --repo example/repo --pr 42 >/dev/null
"$ROOT/bin/bdc" pr-watch-stop ignore example/repo 42 --root "$tmp" >/dev/null
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "ignored=1"
"$ROOT/bin/bdc" pr-watch-stop cleanup --root "$tmp" >/tmp/bdc-pr-ignore-cleanup.out
grep -q "cleanup ok" /tmp/bdc-pr-ignore-cleanup.out
"$ROOT/bin/bdc" pr-watch-stop unignore example/repo 42 --root "$tmp" >/dev/null
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "ignored=0"

printf 'pr-ignore-lifecycle: ok\n'
