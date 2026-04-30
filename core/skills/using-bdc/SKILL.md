---
name: using-bdc
description: Use when a agent session needs to route a task into the BDC harness skills, standards, active plan flow, /execute execution loop, handoff, or PR/watch utilities, and no more specific skill has already matched.
---

# using-bdc

Orient a fresh session to the BDC harness without becoming a broad automatic hook.

Do not wire this skill into `UserPromptSubmit`. Because: it is an orientation skill for choosing a harness route, not a broad automatic hook.

## Step 0: Escape Hatch

If the builder says `别走流程`, `直接做`, `简单点`, or `不走地图`, do not route into the harness map. Acknowledge once and do the smallest direct action.

Exception: do not bypass safety gates for destructive changes, secret access, public upload, deploy, database migration, force push, or irreversible writes.

## Roadmap

```text
/idea -> /plan -> /execute -> /verify -> /ship
```

Use `core/standards/roadmap.md` as the source of truth for the five-station map. `/autoloop` is an explicit automation wrapper, not a sixth station.

Use `core/standards/route-intent.md` as the source of truth for natural-language routing, escape directives, meta questions, and high-risk false-positive routes.

## Route

| User intent | Route |
|---|---|
| Clarify a fuzzy idea before planning | `/idea` |
| Need a written plan | `plan` |
| Start executing an approved plan | `execute` |
| Review completed work independently | `/verify` |
| Decide whether work is ready to ship | `/ship` |
| Explicitly automate an approved plan | `/autoloop` |
| Continue from prior work | `pickup` or `handoff` |
| Watch pull request or GitHub events | `watch-pr` |
| Need local knowledge or domain-specific tooling | Out of BDC core; use a project-specific adapter only if the project already has one |
| Create or improve a skill | Out of BDC core; edit the relevant `SKILL.md` and run `core/scripts/skill-doc-lint.py` |
| Check harness health | `/health` or `bdc doctor` |
| Need standards map | `core/standards/dispatch.md` |

## Active plan check

If the user says "start", "开始", "go", or "执行", first check whether an active plan exists:

```bash
bdc plan resolve
```

If exactly one active plan is selected, route to `/execute`. If multiple filesystem candidates appear, first resolve from current-session evidence: explicit plan path/name in the prompt, the plan just created/reviewed/approved in this session, a current-plan cursor if present, current repo target root, or a clear project/topic match. If one candidate is uniquely supported, route to `/execute` and state the reason. Do not ask the builder solely because the resolver returned multiple stale active plans; ask only when no unique candidate remains after context resolution, or when the next action is destructive/irreversible.

## Health check

Before or after harness self-modification, run:

```bash
bdc doctor
```

Use `bdc rule-lint`, `bdc projection-check`, or `bdc hook-health` as narrower checks when the task is specifically about rules, host projections, or hooks. Use `/health` for the overall no-spend harness health check.

## Checklist references

Load checklist references on demand, not always-on:

| Situation | Reference |
|---|---|
| test design / assertions / E2E patterns | `core/standards/checklists/testing-patterns.md` |
| auth / secrets / input validation / dependency risk | `core/standards/checklists/security.md` |
| web or backend performance risk | `core/standards/checklists/performance.md` |
| UI accessibility | `core/standards/checklists/accessibility.md` |
| fan-out, subagent, or command orchestration | `core/standards/checklists/orchestration.md` |
| migrations / deprecations / simplification / ADRs | `core/standards/checklists/harness-local-rules.md` |
