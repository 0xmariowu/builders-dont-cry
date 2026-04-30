---
name: autoloop
description: Use to run an already-approved plan with bounded autonomy and failure budget.
---

# autoloop

## Contract

Run approved steps until the plan completes or a stop condition triggers.

Runtime gate:

```bash
bdc autoloop --plan <plan>
```

## Rules

- Cannot create or approve a plan.
- Cannot change architecture or dependencies.
- Cannot push, deploy, publish, or perform destructive work by default.
- Stops after repeated failures and writes a handoff.
- Runs explicit `Run:` commands only when the builder or agent passes `--allow-run` after reviewing the command.
- Marks completed steps and writes `.bdc/evidence/autoloop.jsonl`.
