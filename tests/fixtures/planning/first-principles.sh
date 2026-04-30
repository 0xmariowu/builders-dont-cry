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

Add a public fixture.

## First Principles

- Desired invariant: the fixture remains public-safe and reproducible.
- Hard constraints: no private paths and no external network calls.
- Removable parts: skip styling, deployment, and optional automation.
- Smallest mechanism: add one file and verify it exists.
- Attack point: accidental private text in fixture output.
- Decision boundary: return to planning if fixture scope expands.

## Background & Judgment

Frozen decisions: fixture-only plan.

Deferred decisions: none.

## Task Sizing

| Step | Size |
|---|---|
| F001.S1 | XS |

## Delivery Plan

### F001: Fixture

- [ ] F001.S1 Write fixture. Verify: `test -f fixture.txt`. Role: docs.

## Commit Policy

One step, one commit. Exceptions: none.

## Features

Expected files:

| Step | Files |
|---|---|
| F001.S1 | `fixture.txt` |

## Per-step oracle_source

| Step | Source |
|---|---|
| F001.S1 | `README.md` |

## Per-step stop conditions

| Step | Stop condition |
|---|---|
| F001.S1 | Stop on private text. |

## Success Conditions

- Fixture exists.

## Falsification / Stop Conditions

- Private text appears.
PLAN

"$ROOT/bin/bdc" plan first-principles "$plan" | grep -q "ok"
perl -0pi -e 's/Desired invariant: .*/Desired invariant: TBD/' "$plan"
if "$ROOT/bin/bdc" plan first-principles "$plan" >/tmp/bdc-first-principles.out 2>/tmp/bdc-first-principles.err; then
  printf 'first-principles fixture: expected weak invariant failure\n' >&2
  exit 1
fi

printf 'first-principles: ok\n'
