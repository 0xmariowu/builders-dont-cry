#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

"$ROOT/tests/private-inventory-reconcile.sh" \
  "$ROOT/tests/fixtures/parity/private-inventory.md" \
  "$ROOT/docs/capability-matrix.md"

printf 'private-inventory-reconcile-fixture: ok\n'
