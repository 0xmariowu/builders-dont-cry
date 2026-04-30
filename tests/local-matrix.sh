#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

"$ROOT/bin/bdc" doctor >/dev/null
"$ROOT/bin/bdc" projection-check >/dev/null
"$ROOT/tests/install.sh" >/dev/null
"$ROOT/tests/dist-build.sh" >/dev/null

printf 'local-matrix: ok\n'
