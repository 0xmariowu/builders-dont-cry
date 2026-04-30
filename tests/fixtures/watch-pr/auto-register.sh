#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

BDC_HOME="$tmp/.bdc" PR_WATCH_VALIDATE_REMOTE=0 "$ROOT/bin/bdc" pr-watch-register example/repo 42 fixture >/tmp/bdc-pr-watch-register.out
test -s "$tmp/.bdc/watch-pr-state/active/example-repo-42.meta"
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "active=1"

printf 'pr-watch-register: ok\n'
