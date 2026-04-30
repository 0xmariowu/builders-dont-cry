#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
plan="$tmp/plan.md"

cat > "$plan" <<'PLAN'
schema_version: 1
plan_type: atomic-plan-core-v1
target_root: .

## Goal

Change a CLI command interface.

## Interface Contract

- Current behavior: the command has no JSON output flag.
- Proposed behavior: add a JSON output flag while preserving text output.
- Compatibility expectation: existing text output remains default.
- Migration or rollback path: remove the flag without changing default output.
- Verification command: `bdc example --json`
PLAN

"$ROOT/bin/bdc" plan interface-check "$plan" | grep -q "ok"
perl -0pi -e 's/Verification command: `bdc example --json`/Verification command: TBD/' "$plan"
if "$ROOT/bin/bdc" plan interface-check "$plan" >/tmp/bdc-interface-check.out 2>/tmp/bdc-interface-check.err; then
  printf 'interface-contract fixture: expected weak verification failure\n' >&2
  exit 1
fi

printf 'interface-contract: ok\n'
