# Fixture Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: .

## Spec 0

Objective: Create a small public-safe fixture.

Boundaries: Do not touch files outside `examples/fixture.txt`.

Success criteria: The fixture file exists.

Non-goals: No product behavior changes.

Open questions: None.

## Goal

Create a small public-safe fixture.

## Background & Judgment

Local fixture for BDC plan-lint and step-packet tests.

Frozen decisions: use shell fixtures only.

Deferred decisions: none.

## Assumptions

- The test runs from the repository root.

## Alternatives Considered

- Use a generated temporary plan. Rejected because a checked-in fixture is easier to audit.

## Task Sizing

| Step | Size | Why |
|---|---|---|
| F001.S1 | XS | One documentation fixture file. |

## Delivery Plan

- Single fixture phase.

## Commit Policy

- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions

- `examples/fixture.txt` exists.

## Falsification / Stop Conditions

- Stop if the fixture would include private data.

## Per-step expected_files

| Step | Files |
|---|---|
| F001.S1 | `["examples/fixture.txt"]` |

## Per-step oracle_source

| Step | oracle_source |
|---|---|
| F001.S1 | `tests/fixtures/plans/valid-plan.md fixture contract` |

## Per-step stop conditions

| Step | Stop if |
|---|---|
| F001.S1 | `the fixture requires private data` |

## Features

### F001: Fixture — todo

#### Steps

- [ ] S1: Write fixture file ← verify: `test -f examples/fixture.txt` — docs

## Decision Log

- 2026-04-30: Keep this fixture public-safe and local.

## Open Questions

- None.
