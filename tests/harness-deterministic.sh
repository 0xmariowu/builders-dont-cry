#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

"$ROOT/tests/fixtures/routing/dataset-contract.sh" >/dev/null
"$ROOT/tests/fixtures/scope/drift.sh" >/dev/null
"$ROOT/tests/fixtures/verify/tag-obligations.sh" >/dev/null
"$ROOT/tests/fixtures/watch-pr/daemon-mock.sh" >/dev/null

printf 'harness-deterministic: ok\n'
