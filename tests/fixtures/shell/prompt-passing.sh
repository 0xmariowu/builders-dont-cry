#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" prompt-passing --snippet 'printf "%s\n" "$prompt"' >/tmp/bdc-prompt-ok.out
grep -q "prompt-passing-check: ok" /tmp/bdc-prompt-ok.out

if "$ROOT/bin/bdc" prompt-passing --snippet 'eval "$prompt"' >/tmp/bdc-prompt-bad.out 2>/tmp/bdc-prompt-bad.err; then
  printf 'prompt-passing: expected eval prompt to fail\n' >&2
  exit 1
fi
grep -q "unsafe prompt-to-shell" /tmp/bdc-prompt-bad.err

printf 'prompt-passing: ok\n'
