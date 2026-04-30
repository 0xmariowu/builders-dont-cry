#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

packet="$("$ROOT/bin/bdc" step-packet write --plan "$ROOT/tests/fixtures/plans/valid-plan.md" --step F001.S1 --state-dir "$tmp/state")"

test -f "$packet"
grep -q '"step_id": "F001.S1"' "$packet"
grep -q '"role": "docs"' "$packet"

if "$ROOT/bin/bdc" step-packet write --plan "$ROOT/tests/fixtures/plans/valid-plan.md" --step S1 --state-dir "$tmp/state" >/tmp/bdc-step-packet.out 2>/tmp/bdc-step-packet.err; then
  printf 'step-packet-test: expected bare step id failure\n' >&2
  exit 1
fi

printf 'step-packet-test: ok\n'
