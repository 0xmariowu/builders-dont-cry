#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

RULE_LINT_ROOT="$ROOT/core" "$ROOT/bin/bdc" rule-lint --advisory --respect-allowlist >/tmp/bdc-rule-lint.out
grep -q "rule-lint advisory" /tmp/bdc-rule-lint.out
"$ROOT/bin/bdc" rule-lint --self-test >/tmp/bdc-rule-lint-self.out
grep -q "self-test OK" /tmp/bdc-rule-lint-self.out

printf 'rules-lint: ok\n'
