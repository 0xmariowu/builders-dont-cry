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
schema_version: 1
plan_type: atomic-plan-core-v1
target_root: $tmp

## Goal

Scope fixture.

## Background & Judgment

Frozen decisions: shell fixture only.

Deferred decisions: none.

## Task Sizing

| Step | Size |
|---|---|
| F001.S1 | XS |

## Delivery Plan

### F001: Fixture

- [ ] F001.S1 Write one scoped file. Verify: \`test -f src/app.txt\`. Role: coding.

## Commit Policy

One step, one commit. Exceptions: none.

## Features

### F001: Fixture

Expected files:

| Step | Files |
|---|---|
| F001.S1 | \`src/app.txt\` |

## Per-step oracle_source

| Step | Source |
|---|---|
| F001.S1 | \`README.md\` |

## Per-step stop conditions

| Step | Stop condition |
|---|---|
| F001.S1 | Stop on out-of-scope files. |

## Success Conditions

- Scope check passes.

## Falsification / Stop Conditions

- README changes are out of scope.
PLAN

packet="$("$ROOT/bin/bdc" step-packet write --plan "$plan" --step F001.S1)"
mkdir -p "$tmp/src"
printf 'ok\n' > "$tmp/src/app.txt"
"$ROOT/bin/bdc" scope-check --packet "$packet" --allow "$plan" >/tmp/bdc-scope-ok.out
grep -q "scope-check: ok" /tmp/bdc-scope-ok.out

printf 'drift\n' >> "$tmp/README.md"
if "$ROOT/bin/bdc" scope-check --packet "$packet" --allow "$plan" >/tmp/bdc-scope-drift.out 2>/tmp/bdc-scope-drift.err; then
  printf 'scope-drift: expected out-of-scope change to fail\n' >&2
  exit 1
fi
grep -q "out-of-scope change: README.md" /tmp/bdc-scope-drift.err

printf 'scope-drift: ok\n'
