---
name: execute
description: Execute an approved `.bdc/plans/*.md` plan with atomic steps, model-router dispatch, scope checks, progress dashboard updates, fresh verification evidence, and stop conditions. Use when the builder says go, start, execute, continue, 开始做, 做吧, 执行, or equivalent and an approved plan exists.
---

# execute

## Contract

`execute` runs approved plan steps. It does not redesign the plan.

Each step must stay inside its approved scope, produce fresh evidence, update progress state, and stop when the plan's boundaries no longer hold.

## When To Use

Use this workflow when:

- the builder approved a BDC plan
- the builder asks to start, continue, run, or execute the approved work
- an active plan can be resolved from session context or `.bdc/plans/`
- the next step has an executable verify command

Do not use it for pure Q&A, unapproved plans, or tiny direct edits where the builder explicitly skipped BDC flow and no safety gate applies.

## Escape Hatch

If the builder explicitly says to skip the workflow, do the smallest direct action. Still enforce destructive, privacy, release, secret, external-state, and public-publish gates.

## Project Goal Check

If `PROJECT_GOAL.md` exists in the target root, read it before execution. Stop when the approved plan conflicts with the current phase, exit criteria, out-of-scope items, owner decisions, or current risks.

Do not edit `PROJECT_GOAL.md` automatically during execution.

## Plan Resolution

Resolve the active plan with:

```bash
bdc plan resolve --root <target-root>
```

If multiple candidates exist, use session evidence before asking:

- explicit plan path or name in the prompt
- plan just created, reviewed, or approved in this session
- current-plan cursor
- matching target root
- matching project/topic
- most recent unfinished approved plan

Ask the builder only when no unique candidate remains or the next action is destructive or irreversible.

## Per-Step Loop

For each unchecked step:

1. Read the step, expected scope, verify command, oracle source, and stop condition.
2. Resolve the role through `core/standards/model-router.md`.
3. Register or update the progress dashboard.
4. Write a step packet:

```bash
bdc step-packet write --plan <plan> --step <combined-step-id>
```

5. Run the pre-change scope check:

```bash
bdc scope-check --packet <packet>
```

6. Dispatch implementation using the configured executor for the role.
7. Run explicit format, typecheck, lint, or build checks relevant to changed files.
8. Run the plan's verify command.
9. Run the post-change scope check.
10. Record evidence.
11. If verification passes, update the plan checkbox and commit when the project workflow allows.
12. If verification fails, root-cause once, retry within the same scope, then escalate or stop.

## Dispatch Rules

Plans use roles. Hosts map roles to executors.

- `coding`: implementation, refactor, bug fix, or test code
- `docs`: README, docs, standards, and prompt contracts
- `chore`: mechanical maintenance
- `research`: read-only exploration
- `review`: read-only review
- `batch`: independent small outputs
- `orchestration`: coordination and final synthesis

When a two-agent implementation mode is configured, the orchestrator should dispatch coding work to the selected implementation executor. If the host does not support native dispatch, use the configured CLI fallback. If no separate executor exists, the current agent may implement but must still obey scope, evidence, and review gates.

Do not hardcode private model names in the plan. Display the actual executor that ran.

## Prompt Passing

When dispatching to an agent CLI, pass prompts as stdin or a quoted heredoc. Do not concatenate untrusted prompt text into shell commands.

Use `core/standards/prompt-passing.md` for the safety boundary.

## Progress Dashboard

At execution start, register all plan steps. At every step boundary, update:

- step id
- plain-language step description
- planned role
- actual executor
- status
- duration when measured
- result
- fallback or exception
- evidence pointer

Use `core/standards/progress-dashboard.md` and `references/progress-dashboard.md`.

The dashboard is for the builder. Technical logs belong in evidence.

## Evidence Required

Before claiming a step is complete, record:

- plan path
- step id
- target root or commit/worktree reference
- executor and role
- commands run
- exit statuses
- relevant output summary
- scope check result
- verify result
- timestamp
- unresolved risk, if any

No completion claim is valid without fresh verification evidence from the current worktree, commit, or artifact.

## Scope Rules

The step packet defines the approved scope. If the implementation touches files outside scope:

1. Stop before verification, commit, or checkbox update.
2. Report the drift.
3. Ask whether to revise the plan or revert the out-of-scope change.

Do not silently expand scope during execution.

## Failure Handling

On failure:

1. Reproduce or preserve the failing signal.
2. Classify the failure.
3. Form a root-cause hypothesis.
4. Apply the smallest fix inside the current step scope.
5. Re-run the same verification.
6. Stop after repeated similar failures or when the fix needs a plan change.

Use `core/standards/debugging.md` for deeper debugging work.

## Commit And Checkbox Policy

Default policy:

- one plan step equals one logical commit when the repository workflow allows commits
- the plan checkbox update is committed with the code when the plan file is tracked
- if the plan file is local-only or ignored, say so and do not claim the commit contains the plan update

Before claiming code and plan were committed together, check whether the plan file is tracked.

## Stop Conditions

Stop execution when:

- the active plan is missing, unapproved, or stale
- the next step lacks a verify command
- the next step lacks an oracle source for behavior or tests
- scope check fails
- verification cannot run
- implementation requires a dependency, architecture, or product decision not in the plan
- a safety, privacy, release, or external-state gate needs builder approval
- two similar attempts fail without a new hypothesis
- the builder changes the goal

## Anti-Patterns

- Do not claim completion because code was written. Run verification.
- Do not check off a step from confidence or visual inspection.
- Do not combine multiple approved steps into one hidden change.
- Do not change tests to match the implementation unless a new oracle source justifies the change.
- Do not use progress dashboard rows as evidence. They point to evidence; they are not evidence.
- Do not let a fallback executor change cost, security posture, or model family without recording it.

## Related

- `core/standards/plan-management.md`
- `core/standards/model-router.md`
- `core/standards/evidence.md`
- `core/standards/progress-dashboard.md`
- `references/tdd-cycle.md`
- `references/test-fanout.md`

## Verification

For each step, run the plan's verify command fresh and record evidence before saying the step passed.

Run these gates when applicable:

```bash
bdc step-packet write --plan <plan> --step <combined-step-id>
bdc scope-check --packet <packet>
bdc execute --plan <plan> --step <combined-step-id>
bdc progress --root <target-root>
```
