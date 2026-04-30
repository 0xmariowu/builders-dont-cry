---
name: handoff
description: Use to write resumable session state for the next agent.
---

# handoff

## Contract

Write one stable handoff per topic.

Handoffs must include `kind: handoff` so pickup can identify them without guessing markdown shape.

## Required Fields

- status
- project
- plan progress
- files changed
- commits
- decisions
- risks
- next step
- open questions
- evidence

## Rules

- Use a recency guard before overwriting a fresh handoff.
- Aggregate committed, staged, unstaged, and untracked work.
- Keep handoffs local-only by default.
