#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/tests/local-matrix.sh" >/tmp/bdc-local-matrix.out
grep -q "local-matrix: ok" /tmp/bdc-local-matrix.out

printf 'local-matrix-fixture: ok\n'
