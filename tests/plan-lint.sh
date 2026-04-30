#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

"$ROOT/bin/bdc" plan lint "$ROOT/tests/fixtures/plans/valid-plan.md"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cp "$ROOT/tests/fixtures/plans/valid-plan.md" "$tmp/bad-plan.md"
perl -0pi -e 's/F001\.S1/S1/g' "$tmp/bad-plan.md"

if "$ROOT/bin/bdc" plan lint "$tmp/bad-plan.md" >/tmp/bdc-plan-lint.out 2>/tmp/bdc-plan-lint.err; then
  printf 'plan-lint-test: expected bare step id failure\n' >&2
  exit 1
fi

printf 'plan-lint-test: ok\n'
