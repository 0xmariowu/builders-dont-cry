#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" session-registry start --root "$tmp" --session s1 >/tmp/bdc-session-s1.out
grep -q "started s1" /tmp/bdc-session-s1.out

if "$ROOT/bin/bdc" session-registry start --root "$tmp" --session s2 >/tmp/bdc-session-s2.out 2>/tmp/bdc-session-s2.err; then
  printf 'session-registry: expected collision to fail\n' >&2
  exit 1
fi
grep -q "active session collision" /tmp/bdc-session-s2.err

"$ROOT/bin/bdc" session-registry start --root "$tmp" --session s2 --allow-collision >/dev/null
"$ROOT/bin/bdc" session-registry status --root "$tmp" | grep -q "active=2"
"$ROOT/bin/bdc" session-registry end --root "$tmp" --session s1 >/dev/null
"$ROOT/bin/bdc" session-registry status --root "$tmp" | grep -q "active=1"

printf 'session-registry: ok\n'
