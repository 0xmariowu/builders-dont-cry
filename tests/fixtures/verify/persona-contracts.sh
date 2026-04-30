#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" verify-personas >/tmp/bdc-verify-personas.out
grep -q "verify-persona-contracts: ok" /tmp/bdc-verify-personas.out

printf 'verify-persona-contracts: ok\n'
