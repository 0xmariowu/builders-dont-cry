#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf 'expected behavior\n' > "$tmp/spec.md"
plan="$tmp/plan.md"

cat > "$plan" <<PLAN
schema_version: 1
plan_type: atomic-plan-core-v1
target_root: $tmp

## Goal

Use a source-driven check.

## Source-Driven Checks

| Step | Source |
|---|---|
| F001.S1 | \`spec.md\` |
PLAN

"$ROOT/bin/bdc" plan source-check "$plan" | grep -q "ok"
perl -0pi -e 's/spec.md/missing.md/' "$plan"
if "$ROOT/bin/bdc" plan source-check "$plan" >/tmp/bdc-source-check.out 2>/tmp/bdc-source-check.err; then
  printf 'source-driven fixture: expected missing source failure\n' >&2
  exit 1
fi

printf 'source-driven: ok\n'
