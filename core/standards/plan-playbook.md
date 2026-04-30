# Plan Playbook

## Contract

Use this when the builder asks to think, plan, design, compare, or map work before execution. The plan is the agreement between builder and agent. Execution should not silently rewrite that agreement.

BDC planning is not a brainstorm. It is a bounded work order with verifiable steps.

## Required Sequence

1. Restate the requested outcome in one sentence.
2. Check prior art using `core/standards/prior-art-check.md`.
3. Read the relevant current files, docs, tests, scripts, or artifacts before planning edits.
4. Identify constraints, exclusions, and irreversible actions.
5. Write an atomic plan using `core/standards/plan-management.md`.
6. Attach per-step verification commands.
7. Attach oracle sources for behavior, test, interface, or product claims.
8. Include success conditions and stop conditions.
9. Ask for approval before executing non-trivial work.

## Atomic Step Rules

Each step should change at most one production file or one function. If the behavior change requires a directly paired test, the same step may include that one paired test file.

Split the step when it includes:

- a second production file
- a second unrelated test file
- a dependency change
- a public API or schema change
- a migration
- a release or publishing action
- a design decision that the builder has not approved

## Verification Rules

Every step must answer: "How do I prove this step is done?"

Good verification:

- names a command, script, fixture, or review surface
- can fail
- is scoped to the step
- does not depend on the implementing agent's opinion
- records evidence that can be read later

Bad verification:

- "manual check"
- "looks good"
- "agent confirms"
- "run tests" without naming which tests
- "verify in browser" without target path and expected behavior

## Oracle Sources

For coding and test steps, include an oracle source outside the implementing agent's judgment.

Valid oracle sources include:

- builder request
- product spec
- existing behavior
- failing test
- fixture
- public documentation
- issue or PR comment supplied by the builder
- approved interface contract

Invalid oracle sources include:

- implementation code being written
- model intuition
- vague industry practice
- empty, none, or to-be-decided values

## Stop Conditions

Stop and revise the plan when:

- relevant files were not read
- expected behavior is missing
- prior art conflicts with the new request
- a step cannot be verified
- execution would need a new dependency or architecture choice
- the plan grows beyond roughly one session or ten meaningful steps
- the builder asks for something excluded from BDC core

## Builder Presentation

Show the plan in builder language first. Keep detailed commands and file scopes attached, but do not bury the product outcome under tool noise.

The builder should be able to answer:

- Is this the right goal?
- Is the scope small enough?
- What evidence will I get?
- What decisions are still mine?

## Verification

Plan review should reject plans that lack prior-art evidence, per-step verify commands, oracle sources for behavior, or explicit stop conditions.
