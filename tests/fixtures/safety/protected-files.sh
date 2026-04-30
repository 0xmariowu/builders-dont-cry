#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" protect-files --path src/app.txt >/tmp/bdc-protect-ok.out
grep -q "protect-files: ok" /tmp/bdc-protect-ok.out

if "$ROOT/bin/bdc" protect-files --path .env >/tmp/bdc-protect-bad.out 2>/tmp/bdc-protect-bad.err; then
  printf 'protected-files: expected .env to fail\n' >&2
  exit 1
fi
grep -q "protected path" /tmp/bdc-protect-bad.err

"$ROOT/bin/bdc" protect-files --path .env --allow >/tmp/bdc-protect-allow.out
grep -q "approved" /tmp/bdc-protect-allow.out

printf 'protected-files: ok\n'
