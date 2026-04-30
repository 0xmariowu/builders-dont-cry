#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

"$ROOT/tests/fixtures/behavior/contracts.sh"

printf 'behavior-smoke: ok\n'
