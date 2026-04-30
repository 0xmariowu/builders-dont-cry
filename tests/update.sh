#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git clone --no-local "$ROOT" "$tmp/source" >/dev/null 2>&1
git -C "$tmp/source" checkout -B update-test >/dev/null 2>&1
git clone --no-local "$tmp/source" "$tmp/clone" >/dev/null 2>&1

"$tmp/clone/update.sh" --dry-run >/dev/null
"$tmp/clone/update.sh" >/dev/null

printf 'update: ok\n'
