#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp "$ROOT/core/templates/PROJECT_GOAL.md" "$tmp/PROJECT_GOAL.md"
cat > "$tmp/PROJECT_GOAL.md" <<'GOAL'
# Project Goal

## Current Phase

Fixture phase.

## Exit Criteria

- Keep the test local.

## Out Of Scope

- production deploy
GOAL

cat > "$tmp/plan.md" <<'PLAN'
schema_version: 1
plan_type: atomic-plan-core-v1
target_root: .

## Goal

Add a local fixture.
PLAN

"$ROOT/bin/bdc" plan goal-check --root "$tmp" --plan "$tmp/plan.md" | grep -q "ok"
printf '\nThis plan includes production deploy.\n' >> "$tmp/plan.md"
if "$ROOT/bin/bdc" plan goal-check --root "$tmp" --plan "$tmp/plan.md" >/tmp/bdc-goal.out 2>/tmp/bdc-goal.err; then
  printf 'project-goal fixture: expected out-of-scope failure\n' >&2
  exit 1
fi

printf 'project-goal-conflict: ok\n'
