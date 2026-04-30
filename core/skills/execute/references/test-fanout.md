# Test Fan-Out

This reference controls when `/execute` may use multiple test-writer agents or CLI runs to generate tests.

Fan-out is for generating independent test cases after behavior is already decided. It is not for deciding product behavior.

## Judgment Vs Generation

| Owner | May decide | Must not decide |
|---|---|---|
| Main orchestrator | behavior, oracle source, cycle boundary, expected files, merge order | none |
| Test writer | test code for already-decided behavior | product behavior, expected semantics, public API shape |

The test writer turns a chosen behavior into test code. It does not choose the behavior.

## Allowed Scenarios

Fan-out is allowed only when the vertical slice already has stable behavior and an external oracle source.

Allowed:

1. Independent edge cases after the happy path is GREEN.
2. Cross-module test cases where expected files are disjoint.
3. Regression reinforcement where behavior is locked by a bug report, fixture, public docs, prior implementation, or approved invariant.

Each test-writer prompt must include:

- exact behavior
- exact oracle source
- expected file path
- verify command
- instruction not to edit implementation
- instruction not to change product semantics

## Forbidden Scenarios

Do not use fan-out for:

- parallel agents choosing what behavior to test
- multiple agents writing the same test file
- fan-out before the first assertion-level RED/GREEN cycle exists
- vague "increase coverage" work
- resolving product ambiguity
- changing expected behavior without a new oracle source

If behavior is not decided, stop fan-out and return to the main orchestrator or `/plan`.

## Fan-Out Cap

Default cap: 3 test-writer runs per cycle.

Hard cap: 5 test-writer runs per cycle.

Use the lower cap unless there is a clear reason for four or five independent edge cases. Larger fan-out loses context coherence and increases merge risk.

## Merge Rule

Merge generated tests one at a time:

1. Inspect the diff.
2. Keep only tests that preserve the oracle source.
3. Run the target test file.
4. Reject tests that mock internal code, weaken assertions, or invent behavior.

Generated tests are suggestions until the main orchestrator accepts them.

## Worked Example

Behavior already chosen:

```text
Combined step: F002.S1
Behavior: bare step id S1 must be rejected because scope lookup requires FNNN.Sn.
Oracle source: approved step-packet contract.
Expected file: tests/test_step_packet.bats
Verify: bats tests/test_step_packet.bats
```

Allowed fan-out:

- test writer A writes malformed id cases: `S1`, `001.S1`
- test writer B writes unknown feature id case: `F999.S1`
- test writer C writes valid id control: `F001.S1`

Not allowed:

- the test writer decides that bare `S1` should be accepted as shorthand
- the test writer edits implementation
- the test writer rewrites the expected error message without a new external oracle
