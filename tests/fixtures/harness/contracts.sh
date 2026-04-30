#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/tests/harness-deterministic.sh" >/tmp/bdc-harness-deterministic.out
grep -q "harness-deterministic: ok" /tmp/bdc-harness-deterministic.out

printf 'harness-contracts: ok\n'
