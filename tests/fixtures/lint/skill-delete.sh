#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" skill-delete-guard "$ROOT" >/tmp/bdc-skill-guard-ok.out
grep -q "skill-delete-guard: ok" /tmp/bdc-skill-guard-ok.out

mkdir -p "$tmp/core/skills/idea"
if "$ROOT/bin/bdc" skill-delete-guard "$tmp" >/tmp/bdc-skill-guard-bad.out 2>/tmp/bdc-skill-guard-bad.err; then
  printf 'skill-delete: expected missing skills to fail\n' >&2
  exit 1
fi
grep -q "missing or empty" /tmp/bdc-skill-guard-bad.err

printf 'skill-delete: ok\n'
