---
name: skill-snapshot
description: >
  Create a compact, AI-readable session snapshot when a full handoff run is too
  heavy or the host is about to compact context. Use when the builder says
  snapshot, compact handoff, summarize state for next agent, or when a
  pre-compact hook asks for a small recovery artifact. Do not use for pure Q&A
  or as a replacement for verification.
triggers:
  - snapshot
  - compact handoff
  - summarize state
  - next agent
  - precompact
  - 收尾
  - 交接
---

# skill-snapshot

## Contract

One invocation produces one compact snapshot:

1. **Session snapshot** — a short Markdown artifact with stable fields.
2. **Verbal report** — where it was written and the first next action.

This skill does not write private memory notes, global memory, or lessons.
It is a recovery surface for the next agent.

## Snapshot Schema

Use these exact sections:

```md
---
schema_version: 1
kind: session_snapshot
status: active
project: <project>
created_at: <iso timestamp>
---

# <topic>

## Goal
<one sentence>

## Current State
- plan: <path or none>
- branch: <branch or none>
- changed_files:
  - <path> (<staged|unstaged|untracked|committed>)

## Evidence
- <command> -> <pass|fail|not run> (<short result>)

## Decisions
- <decision and reason>

## Risks
- <risk or []>

## Next
<first concrete action>
```

## Process

1. Identify the project root from the current working directory and edited files.
2. Read the active plan, if any.
3. Run `git status --short` and capture changed files.
4. Capture the freshest verification evidence already run in the session.
5. Write the snapshot into the project's local BDC runtime state.
6. Print the snapshot path and first next action.

## Stop Conditions

- No project root can be identified.
- The session has no durable work state to preserve.
- The next action is destructive or publish-like and has not been approved.

## Verification

- The snapshot has `kind: session_snapshot`.
- `## Next` contains a concrete action, not "continue".
- The snapshot does not contain secrets, private paths outside the project, or host auth data.
