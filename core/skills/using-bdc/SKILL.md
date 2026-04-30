---
name: using-bdc
description: Use when deciding whether a request should enter a BDC workflow instead of ordinary chat.
---

# using-bdc

## Contract

Route by user intent, not keyword alone.

Use BDC when the user asks to plan, execute, verify, ship, hand off, pick up, watch PRs, diagnose harness health, or continue autonomous product work.

Stay in discussion mode when the user asks to think, compare, judge, or brainstorm without asking for execution.

## Runtime

```bash
bdc route intent "<prompt>"
```
