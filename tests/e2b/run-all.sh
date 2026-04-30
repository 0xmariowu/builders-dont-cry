#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
offline=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --offline) offline=1; shift ;;
    -h|--help)
      printf 'tests/e2b/run-all.sh [--offline]\n'
      exit 0
      ;;
    *) printf 'e2b-run-all: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 -m json.tool "$ROOT/tests/e2b/manifest.json" >/dev/null

if [ "$offline" = "1" ]; then
  "$ROOT/tests/local-matrix.sh" >/dev/null
  "$ROOT/tests/harness-deterministic.sh" >/dev/null
  "$ROOT/tests/release-artifact-scan.sh" >/dev/null
  printf 'e2b-run-all: ok offline-maintainer-gate\n'
  exit 0
fi

if ! printenv E2B_API_KEY >/dev/null; then
  printf 'e2b-run-all: E2B_API_KEY is required for remote maintainer validation; use --offline only for local smoke\n' >&2
  exit 3
fi

if ! python3 - <<'PY' >/dev/null 2>&1
import e2b
PY
then
  printf 'e2b-run-all: python e2b package is required for remote maintainer validation\n' >&2
  exit 3
fi

exec "$ROOT/tests/e2b/run-remote.py"
