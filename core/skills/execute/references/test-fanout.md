# EXECUTE Test Fan-out

This reference controls when `/execute` may use multiple Spark runs to write test code.

## judgment-vs-generation

| Owner | May decide | Must not decide |
|---|---|---|
| Main Claude / orchestrator | behavior, oracle_source, cycle boundary, expected files, merge order | none |
| Spark test writer | test code for an already-decided behavior | product behavior, expected semantics, public API shape |

Spark is generation-only. It turns a chosen behavior into test code. It does not choose the behavior.

## allowed scenarios

Fan-out is allowed only when the vertical slice already has a stable behavior and external oracle.

Allowed:

1. Same-cycle edge cases after the happy path is GREEN.
2. Cross-module independent cycles where expected files are disjoint.
3. Post-stabilization regression reinforcement where behavior is already locked by bug reports, production data, old implementation diffs, or property invariants.

Each Spark prompt must include:

- exact behavior
- exact `oracle_source`
- expected file path
- verify command
- instruction not to edit implementation

## forbidden scenarios

Forbidden:

- parallel agents choosing what behavior to test
- multiple agents writing the same test file
- fan-out before the first assertion-level RED/GREEN cycle exists
- "increase coverage" as the goal
- using Spark to resolve product ambiguity

If the behavior is not decided, stop fan-out and return to the main orchestrator.

## fan-out cap

Default cap: 3 Spark runs per cycle.

Hard cap: 5 Spark runs per cycle.

Use the lower cap unless there is a clear reason for 4-5 independent edge cases. Larger fan-out loses context coherence and increases merge risk.

## merge rule

Merge generated tests one at a time:

1. inspect the diff
2. keep only tests that preserve the `oracle_source`
3. run the test file
4. reject tests that mock internal code, weaken assertions, or invent behavior

Generated tests are suggestions until the main orchestrator accepts them.

## worked example

Behavior already chosen:

```text
Combined step: F002.S1
Behavior: bare step id S1 must be rejected because scope lookup requires FNNN.Sn.
oracle_source: execute-step-packet contract, combined step id format.
Expected file: tests/test_execute_step_packet.bats
Verify: bats tests/test_execute_step_packet.bats
```

Allowed fan-out:

- Spark A writes malformed id cases: `S1`, `001.S1`
- Spark B writes unknown feature id case: `F999.S1`
- Spark C writes valid id control: `F001.S1`

Not allowed:

- Spark decides that bare `S1` should be accepted as shorthand
- Spark edits `scripts/step-packet.sh`
- Spark rewrites the expected error message without a new external oracle
