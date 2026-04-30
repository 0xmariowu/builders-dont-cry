#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" rule-lint "$ROOT/core/standards" "$ROOT/core/skills" >/tmp/bdc-rule-lint.out
grep -q "rule-lint: ok" /tmp/bdc-rule-lint.out

printf 'rules-lint: ok\n'
