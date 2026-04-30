schema_version: 1
plan_type: atomic-plan-core-v1
target_root: .

## Goal

Create a small public-safe fixture.

## Background & Judgment

Frozen decisions: use shell fixtures only.

Deferred decisions: none.

## Task Sizing

| Step | Size |
|---|---|
| F001.S1 | XS |

## Delivery Plan

### F001: Fixture

- [ ] F001.S1 Write fixture file. Verify: `test -f examples/fixture.txt`. Role: docs.

## Commit Policy

One step, one commit. Exceptions: none.

## Features

### F001: Fixture

Expected files:

| Step | Files |
|---|---|
| F001.S1 | `examples/fixture.txt` |

## Per-step oracle_source

| Step | Source |
|---|---|
| F001.S1 | `README.md` |

## Per-step stop conditions

| Step | Stop condition |
|---|---|
| F001.S1 | Stop if the fixture would include private data. |

## Success Conditions

- Fixture exists.

## Falsification / Stop Conditions

- Any private data in fixture output.
