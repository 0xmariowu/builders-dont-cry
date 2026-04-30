#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

BDC_HOME="$tmp/.bdc" PR_WATCH_VALIDATE_REMOTE=0 "$ROOT/bin/bdc" pr-watch-register example/repo 42 fixture >/dev/null
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" pr-watch-stop example/repo 42 fixture >/dev/null
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "ignored=1"
BDC_HOME="$tmp/.bdc" PR_WATCH_VALIDATE_REMOTE=0 "$ROOT/core/scripts/pr-watch-unignore.sh" example/repo 42 >/dev/null
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "ignored=0"

printf 'pr-ignore-lifecycle: ok\n'
