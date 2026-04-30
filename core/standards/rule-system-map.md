# Rule System Map

This standard defines the source of truth for builder's Claude Code rule system.

## Four Layers

| Layer | Source of truth | Purpose | Runtime behavior |
|---|---|---|---|
| Always-on kernel | `${BDC_HOME:-$HOME/.bdc}/CLAUDE.md` | Tiny global rules that must be present in every session | Auto-loaded by Claude Code memory |
| Skill workflows | `${BDC_HOME:-$HOME/.bdc}/skills/*/SKILL.md` | User-facing workflows such as `/plan`, `/execute`, `/verify`, `/ship`, `/health` | Loaded when a skill is invoked or matched |
| Standards references | `${BDC_HOME:-$HOME/.bdc}/standards/*.md` and `${BDC_HOME:-$HOME/.bdc}/standards/checklists/*.md` | Detailed rules and checklists loaded on demand | Read by skills, plans, or humans when relevant |
| scripts/hooks | `${BDC_HOME:-$HOME/.bdc}/scripts/*` and `${BDC_HOME:-$HOME/.bdc}/settings.json` | Deterministic gates for safety, lint, scope, health, and evidence | Executed by shell commands or Claude Code hooks |

## Always-on Kernel

`CLAUDE.md` is the always-on kernel. Keep it short.

It should contain only:

- language and tone rules for chat
- evidence-first working style
- safety boundaries
- planning trigger conditions
- filesystem hygiene
- pointers to source-of-truth standards

Do not copy full workflows into the kernel. Instead, point to the owning skill or standard. Because: duplicated workflow rules drift and consume every session's attention budget.

## Source of Truth Rules

- `/plan` behavior lives in `skills/plan/SKILL.md` plus `standards/plan-management.md`.
- `/execute` behavior lives in `skills/execute/SKILL.md` plus its `references/`.
- First-principles planning guidance lives in `standards/first-principles.md`; `/plan` decides when to apply it.
- Cross-host shared behavior lives in `standards/cross-host-kernel.md`; the Claude projection lives in `CLAUDE.md`; the Codex projection lives in the external Codex AGENTS host config; drift detection lives in `scripts/cross-host-rule-check.sh`.
- Git branch and worktree lifecycle guidance lives in `standards/git-worktree.md`; worktree helpers are outside BDC public core.
- AI-friendly durable artifact shape lives in `standards/ai-friendly-artifacts.md`; handoff and experience workflows preserve their own schemas.
- Model routing lives in `standards/model-router.md`.
- User-intent routing lives in `skills/using-bdc/SKILL.md` and `standards/dispatch.md`.
- Rule-writing quality lives in `standards/rule-writing.md`, `standards/skill-frontmatter.md`, and `scripts/rule-lint.sh`.
- BDC health lives in `skills/health/SKILL.md`, `scripts/hook-health-check.sh`, and `runtime/doctor.sh`.
- Destructive safety lives in `settings.json`, `scripts/block-destructive.sh`, `scripts/push-gate.sh`, and related safety scripts.

## Movement Policy

When slimming `CLAUDE.md`, every removed rule must have one of these outcomes:

- `Keep in kernel`: still needed always-on.
- `Move to standards`: detailed rule belongs in a reference file.
- `Move to skill`: workflow rule belongs in a skill.
- `Covered by hook/script`: deterministic behavior already enforced.
- `Delete`: dead weight with a documented reason.

Record the decision in `standards/claude-kernel-inventory.md` before rewriting the kernel.

## Conflict Order

Use this order when two rule sources disagree:

1. Hard scripts/hooks and permissions
2. Skills
3. Standards
4. `CLAUDE.md` kernel
5. Model judgment

Do not resolve conflicts by copying both rules into the kernel. Instead, update the source of truth and leave a pointer. Because: duplicate rules make future behavior depend on whichever sentence the model attends to first.
