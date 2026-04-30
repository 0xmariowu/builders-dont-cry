# Execute Progress Dashboard

This reference defines the builder-facing progress surface used by `core/skills/execute/SKILL.md`.

The dashboard has three layers:

- task list or table
- chat header
- dispatch line

Hosts may render these differently. The behavior contract stays the same.

## Task List Or Table

At execution start, register every approved plan step in plan order.

Each row should contain:

```text
<step id> <step description> - <executor>/<role> - <duration> - <result> [exception]
```

Field rules:

- `<step id>`: use the plan id, such as `F001.S1`.
- `<step description>`: short builder-facing description.
- `<executor>`: actual host, model, CLI, or agent that ran the step. Use enough detail to audit fallback behavior.
- `<role>`: plan role from `model-router.md`.
- `<duration>`: measured elapsed time when available. Do not fabricate.
- `<result>`: `passed`, `failed`, `blocked`, or `skipped`.
- `[exception]`: fallback, retry, escalation, degraded host state, or scope drift.

If the host provides a native task UI, mirror this state there. If not, print a compact table and persist state under `.bdc/`.

## Chat Header

Print a header at every step boundary:

```text
[N/M - X%] Current: <step id> <step description>
```

This header prevents the builder from losing orientation when the agent is working autonomously.

## Dispatch Line

Print one plain-language dispatch line before the work starts:

```text
> <step id> <step description> - <executor>/<role> - Business: <plain description>
```

The business description says what outcome the step is trying to produce. It should not be a raw routing tag, command dump, or stack trace.

## Duration Measurement

When duration is shown:

1. Capture start time before dispatch.
2. Capture end time after verification.
3. Compute elapsed time.
4. Attach the measured value to the completed row.

If the host cannot measure reliably, omit duration rather than guessing.

## Evidence Boundary

Dashboard rows are status pointers. They are not evidence.

Every `passed` row must point to evidence that includes:

- verify command or check
- exit status or result
- timestamp
- target commit or worktree state
- scope check result when applicable

## Worked Example

```text
[3/5 - 60%] Current: F001.S4 integration test

passed   F001.S1 add token type       configured-coder/coding   2m18s   passed
passed   F001.S2 wire middleware      configured-coder/coding   5m04s   passed [fallback: default coder]
passed   F001.S3 add validator        configured-coder/coding   4m22s   passed [retry: 1]
active   F001.S4 integration test     configured-coder/coding   started
pending  F001.S5 docs update          docs-executor/docs

> F001.S4 integration test - configured-coder/coding - Business: prove login and authorization work together.
```

## Red Flags

- Completed rows with no evidence pointer.
- Rows that show planned executor instead of actual executor.
- Silent fallback or retry.
- Technical logs pasted into the compact dashboard.
- A dashboard claiming progress while the plan checkbox or evidence state disagrees.
