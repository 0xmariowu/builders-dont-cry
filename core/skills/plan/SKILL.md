---
name: plan
description: Create a reviewed atomic execution plan under `.bdc/plans/` with prior-art checks, role-tagged steps, executable verification, oracle sources, and stop conditions. Use when the builder explicitly asks for `/plan`, says to make a plan, or the request is non-trivial enough that execution would be risky without approval.
---

# plan

## Contract

`plan` turns builder intent into an approved work order. It is not a brainstorm and it is not execution.

The output is one plan file under `.bdc/plans/` plus a reviewer verdict. The builder should be able to approve the plan without reading source code, while the agent should be able to execute it without guessing.

## When To Use

Use this workflow when work involves:

- three or more meaningful steps
- cross-file or cross-module changes
- architecture, dependency, schema, API, security, privacy, payment, release, or deployment decisions
- ambiguous acceptance criteria
- session resume where stale context may change the plan
- any builder request that says `plan`, `break this down`, `make a plan`, or equivalent

For tiny reversible edits, the agent may skip this workflow unless a safety or release gate applies.

## Escape Hatch

If the builder explicitly asks to skip BDC flow, do the smallest direct action. Do not bypass safety gates for destructive actions, secret access, public publishing, deployment, database migration, force push, or irreversible writes.

## Project Goal Check

If `PROJECT_GOAL.md` exists in the target root, read it before writing the plan.

Stop and ask whether to update the goal or narrow the request when the requested work conflicts with:

- current phase
- builder outcome
- exit criteria
- out-of-scope items
- owner decisions
- current risks

Do not edit `PROJECT_GOAL.md` automatically.

## Required Inputs

Before writing the plan, collect:

- target root
- current branch or worktree state when git is available
- builder outcome
- constraints and non-goals
- relevant current files, docs, tests, scripts, issues, or artifacts
- prior-art result from `core/standards/prior-art-check.md`
- first-principles pass from `core/standards/first-principles.md`
- role mapping from `core/standards/model-router.md`

Do not plan against unread files.

## Process

1. Restate the product outcome in one sentence.
2. Check project-safe prior art.
3. Inspect current source or artifacts that constrain the plan.
4. Challenge the premise: name the actual problem and why this is the right scope.
5. Choose the smallest useful phase.
6. Write an atomic plan file under `.bdc/plans/`.
7. Run `bdc plan lint <plan>`.
8. Run `bdc plan review --plan <plan>`.
9. Fix P0/P1 plan issues and re-run review.
10. Present the plan path, reviewer verdict, risks, and next options to the builder.

## Plan File Requirements

The plan must follow `core/standards/plan-management.md` and include:

- title
- granularity declaration
- target root
- objective
- boundaries
- success criteria
- non-goals
- background and judgment
- prior-art block
- first-principles block
- assumptions
- alternatives considered
- task sizing
- delivery plan
- commit policy
- success conditions
- falsification and stop conditions
- features and atomic steps
- per-step oracle sources for behavior or tests
- per-step stop conditions for risky work
- decision log
- open questions with recommendations

## Atomic Step Rules

Each step should change at most one production file or one function. A behavior step may include exactly one directly paired test file.

Split the work when a step includes:

- unrelated production files
- unrelated tests
- dependency changes
- schema or public interface changes
- migrations
- release actions
- new architecture decisions

Each step must include:

- combined step id
- action
- role
- expected scope
- verify command
- oracle source when behavior matters
- stop condition when a false premise would be costly

## Role Labels

Plans use roles, not model versions. Model and executor choices are resolved by `core/standards/model-router.md` and host configuration.

Allowed roles:

- `orchestration`
- `coding`
- `review`
- `docs`
- `research`
- `batch`
- `chore`

Do not write private model names, subscription tiers, or local machine assumptions into the plan.

## Tags

Use tags only when they create real review obligations:

| Tag | Use when |
|---|---|
| `[source-driven]` | framework, SDK, API, library, or current-source behavior matters |
| `[security-sensitive]` | auth, secrets, PII, SQL, shell execution, permissions, or sanitization |
| `[interface]` | API, schema, protocol, module boundary, or contract changes |
| `[adr]` | architecture, storage, protocol, or long-lived decision |
| `[deprecation]` | remove, replace, migrate, sunset, or compatibility risk |
| `[simplify-required]` | complexity must be reduced before or during the change |
| `[debug-required]` | bug, regression, or root-cause work needs RED evidence |

Do not invent tags during execution. Tags are plan-time contracts.

## Reviewer Gate

Plan review is blocking. The builder should see the plan and reviewer verdict together.

The reviewer checks:

- self-contradictions
- missing dependencies
- over-engineering
- verify command executability
- atomicity
- role label correctness
- target root sanity
- source/prior-art coverage
- first-principles specificity
- oracle sources
- stop conditions
- assumptions and alternatives
- release, privacy, and safety boundaries

P0/P1 issues must be fixed before asking the builder to approve execution.

## Output

Present:

```text
Plan written: <path>
Reviewer verdict: <APPROVE | REQUEST_CHANGES>
Main risk: <one sentence>
Next:
1. Say "go" to execute.
2. Tell me what to change in the plan.
3. Defer the plan.
```

Keep this builder-facing. Do not paste the whole plan if the path and summary are enough.

## Stop Conditions

Stop planning when:

- expected behavior is missing
- prior art conflicts with the request
- the target root cannot be identified
- the plan needs private context that cannot be summarized safely
- a verify command cannot be written
- execution would require an unapproved dependency, architecture, or release decision
- the request asks for an excluded BDC capability

## Anti-Patterns

- Do not skip prior-art checks. Because: the agent will re-solve old decisions.
- Do not write "manual check" as verification. Because: execution needs auditable evidence.
- Do not write model versions into the plan. Because: routing belongs to the model router.
- Do not omit oracle sources for behavior or tests. Because: expected behavior must not come from the implementing agent.
- Do not ask the builder to approve a plan before reviewer issues are handled.
- Do not let execution make product, architecture, or safety decisions that belong in the plan.

## Verification

Run:

```bash
bdc plan lint <plan>
bdc plan review --plan <plan>
```

The plan is ready for approval only when lint passes and the review verdict is acceptable.
