#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

printf '%s\n' "OPENROUTER""_API_KEY=secret" > "$tmp/bad.txt"

if "$ROOT/bin/bdc" release-check "$tmp" >/tmp/bdc-negative.out 2>/tmp/bdc-negative.err; then
  printf 'release-check-negative: expected failure\n' >&2
  exit 1
fi

rm "$tmp/bad.txt"
printf '%s\n' "private-project-name" > "$tmp/private-denylist.txt"
printf '%s\n' "private-project-name" > "$tmp/readme.md"

if "$ROOT/bin/bdc" release-check --private-denylist "$tmp/private-denylist.txt" "$tmp" >/tmp/bdc-private-denylist.out 2>/tmp/bdc-private-denylist.err; then
  printf 'release-check-negative: expected private denylist failure\n' >&2
  exit 1
fi

printf 'release-check-negative: ok\n'
