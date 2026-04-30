# Evidence

BDC does not accept "looks good" as evidence.

## Contract

Every meaningful completion claim must point to fresh evidence created after the relevant step started. Evidence should be reproducible enough that a future agent can understand what was checked, what passed, what failed, and what remains risky.

## Evidence Record

Evidence records should include:

- command or review action
- exit code or verdict
- timestamp
- target root
- plan id and step id when applicable
- git HEAD when available
- relevant output summary
- artifact path when applicable
- risk or limitation when verification is partial

## Freshness

Evidence is stale when:

- git HEAD changed after the evidence was created
- files in the step scope changed after the evidence was created
- the evidence predates the current plan step
- the evidence does not exercise the changed behavior

`/ship` requires verify evidence bound to the current HEAD.

## What Does Not Count

- "looks good"
- "should work"
- "I reviewed it" with no diff, command, or artifact
- a passing command that does not touch the changed behavior
- screenshots or manual checks without scope, timestamp, and result

## Stop Conditions

- Stop before claiming completion if no fresh evidence exists.
- Stop before ship if the latest verify verdict is stale.
- Stop if a failure was observed and no follow-up command proves the fix.

## Runtime Gates

Use:

```bash
bdc execute --plan <plan> --step <F001.S1>
bdc completion-claim --root <path> --claim "<claim>"
bdc verify --root <path>
bdc ship --root <path>
```
