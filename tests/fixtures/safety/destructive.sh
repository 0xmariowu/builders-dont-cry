#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" block-destructive --command "printf ok" >/tmp/bdc-destructive-ok.out
grep -q "block-destructive: ok" /tmp/bdc-destructive-ok.out

if "$ROOT/bin/bdc" block-destructive --command "rm -rf /tmp/example-documents" >/tmp/bdc-destructive-bad.out 2>/tmp/bdc-destructive-bad.err; then
  printf 'destructive: expected rm -rf to fail\n' >&2
  exit 1
fi
grep -q "blocked destructive command" /tmp/bdc-destructive-bad.err

"$ROOT/bin/bdc" block-destructive --command "rm -rf /tmp/example-documents" --approved >/tmp/bdc-destructive-approved.out
grep -q "approved destructive command" /tmp/bdc-destructive-approved.out

printf 'destructive: ok\n'
