# BDC Roadmap

This standard defines the user-facing map for builder's Claude Code BDC.

## Five Stations

```text
/idea -> /plan -> /execute -> /verify -> /ship
```

| Station | User entry | Purpose | Output |
|---|---|---|---|
| Idea | `/idea` | Clarify a fuzzy idea before planning | one-page idea brief |
| Plan | `/plan` | Freeze scope, decisions, sizing, tags, and executable steps | reviewed plan file |
| Build | `/execute` | Execute approved plan steps with evidence, scope checks, commits, and checkbox progress | verified commits + checked plan steps |
| Verify | `/verify` | Independent review of finished work | APPROVE or REQUEST_CHANGES |
| Ship | `/ship` | Local-first release readiness decision | GO or NO-GO + rollback plan |

## Escape Hatch

Do not force the roadmap when the user asks for a smaller interaction. Instead, take the smallest direct action. Because: the roadmap is a navigation aid, not a tax on simple work.

Trigger phrases:

- `别走流程`
- `直接做`
- `简单点`
- `不走地图`

When triggered, acknowledge once and do the smallest direct action. Do not mention or invoke the five-station map again unless the user asks.

Exception: the escape hatch does not bypass safety. Destructive changes, secret access, public upload, deploy, database migration, force push, and irreversible writes still require the normal safety gate.

## Autoloop

`/autoloop` is not a sixth station. It is an explicit automation wrapper that may later run:

```text
execute -> verify -> ship
```

Only use it after an approved plan exists. Do not auto-enter `/autoloop` from `/idea` or `/plan`.

Stop after two accumulated failures and write a handoff. Do not use `/autoloop` for destructive operations, push, publish, deploy, or PR creation unless the plan and `/ship` both say that action is in scope and the owner explicitly approves it.

## Health

Use `/health` for BDC health. Remote sandbox validation is a maintainer release gate, not a separate user-facing skill.
