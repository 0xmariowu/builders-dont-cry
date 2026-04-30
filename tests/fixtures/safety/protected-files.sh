#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

printf '{"tool_input":{"file_path":"src/app.txt"}}\n' \
  | bash "$ROOT/core/scripts/protect-files.sh" >/tmp/bdc-protect-ok.out

if printf '{"tool_input":{"file_path":"package-lock.json"}}\n' \
  | bash "$ROOT/core/scripts/protect-files.sh" >/tmp/bdc-protect-lock.out 2>/tmp/bdc-protect-lock.err; then
  printf 'protected-files: expected lockfile to fail\n' >&2
  exit 1
fi
grep -q "lockfile" /tmp/bdc-protect-lock.err

if printf '{"tool_input":{"file_path":".git/config"}}\n' \
  | bash "$ROOT/core/scripts/protect-files.sh" >/tmp/bdc-protect-git.out 2>/tmp/bdc-protect-git.err; then
  printf 'protected-files: expected .git internals to fail\n' >&2
  exit 1
fi
grep -q ".git internals" /tmp/bdc-protect-git.err

printf 'protected-files: ok\n'
