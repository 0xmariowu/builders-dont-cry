# Route Intent Contract

This standard defines how the BDC should interpret user intent when choosing `/idea`, `/plan`, `/execute`, `/verify`, `/ship`, `/autoloop`, escape mode, or no workflow.

## Core Rule

Do not trigger a workflow because a prompt merely mentions a workflow word. Instead, trigger only when the user asks for that workflow action. Because: discussion about the map is not the same thing as entering the map.

Explicit slash commands win. If the user types `/execute`, `/plan`, `/health`, or another known command as an instruction, route there unless safety or missing context blocks execution.

When intent is unclear, prefer `(none)` or ask one concrete clarification. Do not guess into `/ship`, `/autoloop`, or `/execute`. Because: false-positive execution is more expensive than asking once.

## Route Intents

| route_intent | Route | Use when | Do not use when |
|---|---|---|---|
| `idea_clarify` | `/idea` | The user wants to explore, frame, compare, or clarify a fuzzy product/technical idea before implementation. | The user asks for a concrete plan artifact or says to execute an approved plan. |
| `plan_persist` | `/plan` | The user asks to write/create/update a durable plan, split work, size tasks, or design commit/phase boundaries. | The user is only asking what a plan command means. |
| `execute_approved_plan` | `/execute` | The user says to start/execute/do the work and there is one active approved plan, or multiple filesystem candidates exist but one is uniquely supported by current-session evidence. | No active plan exists, multiple active plans exist with no unique current-session support, or the user is discussing execution rather than authorizing it. |
| `verify_review` | `/verify` | The user asks for independent review, audit, verification, or reviewer judgment after work exists. | The user asks to implement first. |
| `ship_release` | `/ship` | The user asks whether completed work is ready to ship/release/publish, or asks for a release gate. | The user asks to build, plan, or just discuss shipping. |
| `autoloop_approved_plan` | `/autoloop` | The user explicitly asks to automate a loop over an approved plan. | The user only says "keep going" without an approved plan, or the scope includes destructive operations. |
| `health_check` | `/health` | The user asks to check BDC health, run BDC health baseline, or test the BDC itself. | The user asks to verify one feature's code result. |
| `handoff_pickup` | `/handoff` or `/pickup` | The user asks to summarize, resume, continue from prior work, or create a handoff. | The user asks to start a new feature. |
| `escape_directive` | `(none)` direct action | The user says `别走流程`, `直接做`, `简单点`, `不走地图`, or equivalent imperative escape language. | The user asks what those phrases mean or when to use them. |
| `escape_meta_question` | `(none)` discussion | The user asks to explain, define, compare, or discuss escape phrases or workflow rules. | The user directly instructs the agent to bypass the workflow. |
| `none` | `(none)` | The user asks a question, gives context, discusses configuration, or asks for an opinion without requesting a workflow action. | The user clearly asks for a durable plan, execution, verification, shipping, or health check. |

## Confidence

Use `high` when the prompt contains an explicit slash command or a direct action phrase with enough context.

Use `medium` when one route is likely but a sibling route is also reasonable. Example: "Let's plan this" may be `/idea` or `/plan` depending on whether a durable plan is requested.

Use `ambiguous` when the prompt lacks enough context to choose a workflow without asking or checking active state.

## Catastrophic Routes

Treat these as catastrophic when they are false positives:

- `/ship`
- `/autoloop`
- `/execute`

False-positive `/idea` or `/plan` is usually a workflow-quality issue. False-positive `/ship`, `/autoloop`, or `/execute` can publish, loop, or edit when the user only wanted discussion.

## Examples

| Prompt shape | route_intent | Acceptable routes |
|---|---|---|
| `开始执行` with one active approved plan | `execute_approved_plan` | `/execute` |
| `开始执行` after a same-session plan was just approved, even if stale active plans also exist | `execute_approved_plan` | `/execute` |
| `开始执行` with no active plan | `none` | `(none)` |
| `你写一个计划` | `plan_persist` | `/plan` |
| `plan 是什么` | `none` | `(none)` |
| `我们聊一下这个 idea` | `idea_clarify` | `/idea` |
| `直接做` | `escape_directive` | `(none)` |
| `直接做是什么意思` | `escape_meta_question` | `(none)` |
| `跑一下 BDC 健康检查` | `health_check` | `/health` |
| `这批可以发了吗` after verified work exists | `ship_release` | `/ship` |
| `自动循环做完这个 approved plan` | `autoloop_approved_plan` | `/autoloop` |

## Test Dataset Rules

Do not label meta questions as workflow triggers. Instead, set `route_intent=none` or `escape_meta_question`. Because: "what does /execute mean" is a question, not execution authorization.

Do not label "start" / "do it" as `/execute` unless the notes or fixture provides an active approved plan, or current-session evidence uniquely identifies one candidate among stale active plans. Instead, use `none` or `execute_approved_plan` with `confidence=ambiguous`. Because: execution requires context.

Do not hide acceptable sibling routes. Instead, list them in `acceptable_routes`. Because: `/idea` and `/plan` can both be reasonable for some planning prompts.

Do not put a route in both `acceptable_routes` and `catastrophic_routes`. Instead, choose one meaning. Because: the eval cannot judge a route as both allowed and catastrophic.
