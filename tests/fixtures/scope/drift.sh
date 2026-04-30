#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
git -C "$tmp" config user.email "bdc@example.com"
git -C "$tmp" config user.name "BDC Test"
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

plan="$tmp/plan.md"
cat > "$plan" <<PLAN
# Scope Fixture

> Granularity: one file.
> Target root: $tmp
> Plan schema: atomic-plan-core-v1

## Goal

Scope fixture.

## Background & Judgment

Frozen decisions: shell fixture only.

Deferred decisions: none.

## Assumptions

- Test repository exists.

## Alternatives Considered

- Use product code. Rejected because this is a fixture.

## Delivery Plan

- Single scope-check fixture.

## Commit Policy

- One step, one commit. Exceptions: none.

## Success Conditions

- Scope check rejects README drift.

## Falsification / Stop Conditions

- Stop if README changes are allowed.

## Per-step expected_files

| Step | Files |
|---|---|
| F001.S1 | \`["src/app.txt"]\` |

## Per-step oracle_source

| Step | Source |
|---|---|
| F001.S1 | \`README.md fixture source\` |

## Per-step stop conditions

| Step | Stop condition |
|---|---|
| F001.S1 | \`Stop on out-of-scope files.\` |

## Features

### F001: Fixture — todo

#### Steps

- [ ] S1: Write one scoped file ← verify: \`test -f src/app.txt\` — coding

## Decision Log

- Fixture.

## Open Questions

- None.
PLAN

packet="$("$ROOT/bin/bdc" step-packet write --plan "$plan" --step F001.S1)"
"$ROOT/bin/bdc" scope-check --phase pre --packet "$packet" >/dev/null
mkdir -p "$tmp/src"
printf 'ok\n' > "$tmp/src/app.txt"
"$ROOT/bin/bdc" scope-check --phase post --packet "$packet" | grep -q '^0$'

printf 'drift\n' >> "$tmp/README.md"
if "$ROOT/bin/bdc" scope-check --phase post --packet "$packet" >/tmp/bdc-scope-drift.out 2>/tmp/bdc-scope-drift.err; then
  printf 'scope-drift: expected out-of-scope change to fail\n' >&2
  exit 1
fi
grep -q '^1$' /tmp/bdc-scope-drift.out

printf 'scope-drift: ok\n'
