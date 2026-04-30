# Harness Routing

## Contract

BDC takes over only when the builder asks for a product workflow that needs execution, evidence, continuity, review, or release control.

BDC should not take over ordinary discussion just because a workflow word appears. The route is based on intent, not keyword presence.

## Primary Workflow Intents

| Intent | Route | Builder Signal |
|---|---|---|
| Shape an idea | `idea` | "help me figure out what to build", "turn this into a spec" |
| Make a plan | `plan` | "make a plan", "break this down", "what should we do" |
| Execute approved work | `execute` | "start", "do it", "implement", "continue the plan" |
| Verify completed work | `verify` | "check it", "review", "prove it works" |
| Prepare release | `ship` | "can we ship", "release", "publish", "merge" |
| Watch async PR work | `watch-pr` | "watch this PR", "follow CI/review", "keep an eye on it" |
| Close a session | `handoff` | "handoff", "wrap up", "summarize for next session" |
| Resume a session | `pickup` | "pick up", "resume", startup handoff table selection |
| Diagnose harness | `health` | "doctor", "health", "why is BDC not working" |
| Run repeated repair | `autoloop` | "keep fixing until green", "auto loop" |

## Routing Output

A router decision must include:

- `workflow`
- `confidence`: `high`, `medium`, or `low`
- `reason`: one sentence grounded in the builder's ask
- `session_context`: whether active plan, handoff, PR watch, or goal state influenced the route
- `next_action`: execute, ask one clarifying question, or stay in discussion

## Session-Aware Rules

Use current session state before asking the builder what to do:

- If an approved active plan exists and the builder says "continue", route to `execute`.
- If startup shows a handoff table and the builder selects a row, route to `pickup`.
- If a PR watch is active and the builder asks "what happened", route to `watch-pr` summary.
- If evidence is missing after a completion claim, route to `verify`.
- If release is requested without fresh verification, route to `ship` but block at the verification gate.

## Non-Takeover Cases

Stay in ordinary discussion when:

- the builder asks about BDC itself
- the prompt quotes or compares workflow names
- the builder asks for a judgment without requesting execution
- the request is casual Q&A
- routing confidence is low and no active session state resolves it

Ask at most one concise clarifying question when the wrong route could cause edits, publishing, or external state changes.

## Stop Conditions

Do not route into execution when:

- there is no approved plan for non-trivial changes
- the active plan conflicts with the latest builder instruction
- the request would use an excluded capability
- the host adapter cannot enforce required evidence or privacy gates
- the route depends on private state that cannot be disclosed or summarized safely

## Verification

Routing behavior should be tested with positive and negative prompt fixtures. A prompt that merely mentions `/ship`, `/verify`, or `watch-pr` must not trigger that route unless the builder asks for the action.
