# Rule System Map

This standard defines where each BDC behavior should live.

## Four Layers

| Layer | Source of truth | Purpose | Runtime behavior |
|---|---|---|---|
| Always-on kernel | `core/kernel.md` plus host projections | Small rules present in every session | Loaded by host instructions |
| Skill workflows | `core/skills/*/SKILL.md` | User-facing workflows such as idea, plan, execute, verify, ship | Loaded when matched or invoked |
| Standards references | `core/standards/*.md` | Detailed rules and checklists | Read on demand by skills and agents |
| Scripts/hooks | `core/scripts/*`, `runtime/*`, host settings | Deterministic safety, evidence, and release gates | Executed by CLI or hooks |

## Source Of Truth Rules

- Idea shaping lives in `core/skills/idea/SKILL.md`.
- Planning lives in `core/skills/plan/SKILL.md`, `core/standards/plan-management.md`, and `core/standards/plan-playbook.md`.
- Execution lives in `core/skills/execute/SKILL.md`, `core/scripts/execute.sh`, and step packet gates.
- Bounded autonomy lives in `core/skills/autoloop/SKILL.md` and `core/scripts/autoloop.sh`.
- Verification lives in `core/skills/verify/SKILL.md`, `core/agents/*.md`, and `core/standards/personas/*.md`.
- PR watching lives in `core/skills/watch-pr/SKILL.md` and `core/scripts/watch-pr.sh`.
- Session continuity lives in `core/skills/handoff`, `core/skills/pickup`, and `core/standards/session-continuity.md`.
- Hook wiring lives in `core/scripts/install-claude-hooks.sh`, `runtime/claude-code-hook.sh`, and generated `hooks/hooks.json`.
- Public safety lives in `core/standards/public-repo.md` and `runtime/release-check.sh`.

## Movement Policy

When slimming host projections, every removed rule must have one of these outcomes:

- keep in kernel
- move to standards
- move to skill
- cover by script or hook
- delete with a documented reason

Do not duplicate a full workflow into host projections. Keep projections as pointers and invariants.
