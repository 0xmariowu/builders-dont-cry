# AI Dispatch Table

> Internal reference for AI auto-dispatch. The builder describes intent; the agent selects the BDC workflow and executable gates.

## Core Rule

One agent per task unless the work is genuinely independent. Keep the main context clean.

- Read-only investigation may fan out when agents inspect independent domains and do not write files.
- Code-writing agents must serialize unless an approved plan gives disjoint file scopes.
- If two writers need the same file, split the work into sequential plan steps.
- Any durable plan, handoff, event, evidence, or routing artifact belongs under `${BDC_HOME:-$HOME/.bdc}` or project `.bdc/`, not in chat-only memory.

## Spawn Preamble

When spawning any subagent, include:

- project name or repo root
- current branch
- active plan path and step id, when present
- task description
- expected files or read-only scope
- what "done" means
- required return shape

When a plan task is active, include the verbatim task spec from the plan. The reviewer must first verify each requirement in the task spec against the diff, then do quality review.

## Prior Art Rule

For planning, architecture, tool selection, or risk-heavy design, search configured prior-art sources before proposing solutions. If no source is configured, say so and continue from repo evidence. Do not invent a private knowledge base path.

## Model Routing Defaults

Full rules live in [`model-router.md`](model-router.md).

Quick reference:

| Role | Default route |
|---|---|
| orchestration | current host session |
| coding | Codex or host coding agent |
| docs/chore | lower-cost coding-capable route |
| research | read-only exploration agent |
| batch/private local work | local model when configured |
| review/security/final judgment | strongest available review route |

Key rules:

- Agent spawn count >= 2: set an explicit non-default model unless the host does not support model selection.
- Code-writing work should prefer the coding route, not an open-ended general agent.
- High-volume batch work should prefer the configured batch/local route.
- If the same coding route fails twice on the same task, stop escalating retries and return the failure evidence.

## Fully Automatic Hooks

| Event | What runs | Source |
|---|---|---|
| Before destructive shell commands | destructive command guard | `block-destructive.sh` |
| Before git push or PR creation | push gate, review marker, branch check | `push-gate.sh` |
| Before Agent spawn | model/routing reminder | `agent-routing-guard.sh` |
| After file edits | protected-file and quality gate checks | `post-edit-combined.js` / `post-edit-quality-gate.sh` |
| After shell commands | operation log and PR auto-detect | `bash-postuse-dispatcher.sh` / `pr-watch-auto-detect.sh` |
| Session start | roadmap, cleanup, watch registration, pickup hint | session-start hook scripts |
| Prompt submit | PR event flush and skill trigger hint | `pr-events-flush.sh`, `skill-trigger-hint.sh` |
| Pre-compact | handoff reminder | PreCompact hook |

## Push Gate Protocol

Review marker format: `{unix_timestamp} {short_commit_hash}`.

- After review passes: write the marker to the project `.bdc` state.
- Push hook validates that the marker hash matches current HEAD.
- Marker is one-time-use and removed after push.

## Intent Dispatch

| Builder intent | AI route | Evidence gate |
|---|---|---|
| Clarify a fuzzy idea | `/idea` | outcome, constraints, open questions |
| Write a plan | `/plan` | plan lint, reviewer verdict, per-step verify command |
| Execute approved work | `/execute` | step packet, verify output, scope check |
| Run bounded autonomy | `/autoloop` | loop attempts, failure budget, final state |
| Verify completed work | `/verify` | `Verified HEAD`, review findings, test/security evidence |
| Check security of completed work | `/verify --deep` with security persona | security findings and unresolved risk |
| Check tests or coverage | `/verify --deep` with test persona | test evidence and gaps |
| Watch PR / CI / review | `/watch-pr` | event log, PR status, action tags |
| Decide release readiness | `/ship` | GO/NO-GO, rollback, privacy and release gates |
| Resume prior work | `/pickup` | selected handoff, current delta, next step |
| Close current session | `/handoff` | stamped handoff file and next-session command |
| Check BDC health | `/health` | doctor/hook health output |

## Canonical Tool Per Task

| Task | Canonical route |
|---|---|
| Plan creation | `/plan` |
| Plan execution | `/execute` |
| Autonomous execution loop | `/autoloop` |
| Code review for completed work | `/verify --deep` → `verify-code-reviewer` |
| Test strategy review | `/verify --deep` → `verify-test-engineer` |
| Security audit | `/verify --deep` → `verify-security-auditor` |
| Release decision | `/ship` |
| PR async state | `/watch-pr` |
| Session continuity | `/handoff` and `/pickup` |

## Mandatory Reviewer

For valuable output such as new behavior, refactors, architecture changes, or release decisions:

1. Run the appropriate verify route before reporting done.
2. If reviewer finds issues, fix and rerun the relevant gate.
3. Skip only for trivial docs/config edits where the risk is clearly low.
4. Always perform scope drift check before completion.
5. Report critical issues and evidence first; keep summaries secondary.
