#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" pr-auto-register --root "$tmp" --repo example/repo --pr 42 --reason fixture >/tmp/bdc-pr-auto-register.out
grep -q "registered example/repo#42" /tmp/bdc-pr-auto-register.out
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "active=1"

printf 'pr-auto-register: ok\n'
