# Route Intent Contract

Use this standard when deciding whether a builder prompt should enter a BDC workflow.

## Contract

Do not trigger a workflow because a prompt merely mentions a workflow word. Instead, trigger only when the builder asks for that workflow action. Because: discussion about the map is not the same thing as entering the map.

Explicit slash commands or direct BDC commands win when they are used as instructions. If the builder types `/verify`, `bdc verify`, `/ship`, or another known command as an action, route there unless safety or missing context blocks execution.

When intent is unclear, prefer `discussion` or one concrete clarification. Do not guess into `ship`, `autoloop`, or `execute`. Because: false-positive execution can edit, loop, or publish when the builder only wanted discussion.

## Routes

| Intent | Workflow | Use when | Do not use when |
|---|---|---|---|
| idea_clarify | `idea` | The builder wants to explore, frame, compare, or clarify a fuzzy idea before implementation. | The builder asks for a durable plan or approved execution. |
| plan_persist | `plan` | The builder asks to write, update, split, size, or review a plan. | The builder is only asking what planning means. |
| execute_approved_plan | `execute` | The builder authorizes implementation and one active approved plan is clear. | No approved plan exists, multiple candidates exist with no clear session evidence, or the prompt is only discussion. |
| autoloop_approved_plan | `autoloop` | The builder explicitly asks to continue an approved plan autonomously. | The scope includes destructive, deploy, privacy, or unclear operations. |
| verify_review | `verify` | The builder asks for independent review, audit, verification, or reviewer judgment after work exists. | The builder asks to implement first. |
| ship_release | `ship` | The builder asks whether completed work is ready to ship, release, publish, or merge. | The builder asks to build, plan, or just discuss shipping. |
| watch_pr | `watch-pr` | The builder asks to watch PR, CI, review, merge, or post-merge state. | The builder asks for general GitHub advice without an active PR. |
| handoff | `handoff` | The builder asks to summarize, wrap up, or leave state for a future session. | The builder asks to continue now. |
| pickup | `pickup` | The builder asks to resume prior work or load a handoff. | The builder starts a new task. |
| health_check | `health` | The builder asks to check BDC or harness health. | The builder asks to verify a product change. |
| escape_direct | `discussion` or direct action | The builder says to skip the workflow for a small direct task. | The task is safety-sensitive, release-related, or irreversible. |

## Confidence

- `high`: explicit command or direct action phrase with enough context.
- `medium`: one route is likely but a sibling route is plausible.
- `low`: route is only a hint.

Low-confidence routes must be hints, not forced workflow changes.

## Catastrophic False Positives

Treat these as catastrophic when wrong:

- `ship`
- `autoloop`
- `execute`

False-positive `idea` or `plan` is usually just slow. False-positive `ship`, `autoloop`, or `execute` can create real changes.

## Evidence Required

- The prompt text or normalized route fixture.
- The selected workflow.
- Confidence.
- Reason.
- Whether BDC should run.

## Stop Conditions

- Stop before execution if no approved plan can be uniquely resolved.
- Stop before ship if no fresh verify verdict exists.
- Stop before autoloop if the plan includes destructive, deploy, or public-release actions.
- Stop if a prompt asks about a workflow instead of asking to run it.

## Runtime Gate

Use:

```bash
bdc route intent "<prompt>"
bash tests/fixtures/routing/dataset-contract.sh
```
