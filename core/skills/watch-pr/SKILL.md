---
name: watch-pr
description: Use to track PR, CI, review, and post-merge state asynchronously.
---

# watch-pr

## Contract

Observe PR state and surface only relevant action tags.

Runtime gates:

```bash
bdc watch-pr register <repo> <pr>
bdc watch-pr daemon --once
bdc watch-pr flush
bdc watch-pr auto-remediate <repo> <pr> --dry-run
```

## Action Tags

- `watching`
- `in_progress`
- `auto_handling`
- `human_action_required`
- `done`

Only `human_action_required` should be framed as needing builder action.

## Rules

- Polling is the source of truth; webhook or hook paths are accelerators.
- Repeated state does not create repeated alerts.
- Post-merge status is tracked separately from PR status.
- Sensitive paths or workflows route to `human_action_required`.
