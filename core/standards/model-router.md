# Model Router

Use this standard when a plan, skill, or runtime needs to choose an executor.

## Contract

Plans use roles, not concrete model names. Host adapters map roles to available executors.

Concrete model versions belong in adapter configuration or user configuration. Do not bake private subscription details, local model names, or one user's cost choices into public plans. Because: the same plan should run on Claude Code, Codex, Cursor, or a future host.

## Role Index

| Role | Use for | Default host behavior |
|---|---|---|
| `orchestration` | planning, coordination, final synthesis | current host default |
| `coding` | implementation, refactor, bug fix, tests | strongest configured coding executor |
| `review` | independent completed-work review | read-only reviewer or verify agent |
| `docs` | README, docs, standards, prompts | configured docs executor or current host |
| `research` | large read-only exploration | read-only explorer where available |
| `batch` | many small independent labels/checks | configured batch executor or CLI fallback |
| `chore` | mechanical maintenance | configured fast executor |

## Cross-Model Review Rule

For plan-driven coding, chore, or docs work, the reviewer should be independent from the writer when the host can provide that. Independence can mean a different model family, a native read-only reviewer persona, or a separate toolchain.

Do not treat the same context that wrote the change as sufficient final review. Because: confirmation bias is the failure BDC is designed to catch.

## Dispatch Rules

- Use `coding` for behavior changes, tests, refactors, and CI workflow code.
- Use `docs` for public docs, skills, standards, and prompt contracts.
- Use `review` only for read-only review.
- Use `research` only when the task is read-heavy and should not pollute the main context.
- Use `batch` only when outputs are independent and mergeable.
- If two attempts fail on the same task, stop and summarize instead of model-hopping.

## Display Contract

Builder-facing progress lines should show the actual executor that ran, not the executor that was originally planned.

Required display fields:

- step id
- short step description
- executor or host
- role
- result

Do not show raw routing tags as the primary builder-facing language. Instead translate them into plain product language.

## Evidence Required

- role
- host
- selected executor
- source: default or config
- fallback used, if any

## Runtime Gate

Use:

```bash
bdc route model --role coding --host claude-code
bdc route model --role review --host codex
```
