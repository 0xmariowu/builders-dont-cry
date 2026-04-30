# Builder Workflow

BDC is designed for builders who prefer to guide outcomes instead of reading every line of code.

## 1. Idea

Use `idea` when the request is still fuzzy.

Output:

- problem
- user or job
- success signal
- non-goals
- open questions
- next action

BDC should not write code in this stage.

## 2. Plan

The plan freezes scope before execution.

Required ideas:

- target root
- atomic steps
- combined step ids such as `F001.S1`
- verify command per step
- oracle source per coding/test step
- stop conditions
- expected files
- role routing

The builder approves the plan before execution.

## 3. Execute

Agents execute one approved step at a time.

BDC requires:

- active plan resolution
- step packet
- scope snapshot
- executor invocation record
- verification command
- evidence record
- scope check

## 4. Verify

Verification is independent from implementation.

Every verdict includes:

- verdict
- evidence reviewed
- risks
- next action
- `Verified HEAD`

Deep verification uses read-only specialist reviewers for code, tests, and security.

## 5. Watch PR

PR watch observes async state:

- CI changes
- review decisions
- unresolved threads
- merge state
- post-merge status

The dashboard uses action tags. Only `human_action_required` should be framed as needing the builder.

## 6. Ship

Ship is a GO/NO-GO decision.

BDC requires:

- fresh verification for the current HEAD
- risk summary
- rollback path
- privacy release gate for public releases

## 7. Handoff and Pickup

Handoff writes resumable state.

Pickup loads only an explicit selection. Startup resume may show candidates, but it does not auto-load private state.
