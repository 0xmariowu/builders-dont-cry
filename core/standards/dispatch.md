# BDC Dispatch

This is the public routing map for BDC sessions. It keeps host-specific
details out of the always-on kernel while giving agents one place to
look when intent is unclear.

## Core Rule

User describes intent. The agent chooses the smallest BDC route that
fits the request, runs executable checks where available, and reports
evidence instead of assurance.

Do not route into tools outside BDC core unless the project already has
a local adapter and the user explicitly wants that adapter used.

## Lifecycle Routes

| User intent | Route | Evidence surface |
|---|---|---|
| Shape a fuzzy idea | `idea` | idea brief and unresolved questions |
| Write or revise a plan | `plan` | plan file, `bdc plan lint`, plan review |
| Execute an approved plan | `execute` | step packet, verify command, evidence JSONL, scope check |
| Let the agent continue bounded work | `autoloop` | max-failure budget, per-step verify, handoff on stop |
| Independently check finished work | `verify` | reviewer verdicts and fresh HEAD evidence |
| Decide whether to release | `ship` | GO / NO-GO, risk, rollback plan |
| Save session state | `handoff` | runtime handoff topic file |
| Resume selected state | `pickup` | explicit row selection, loaded handoff |
| Watch async PR state | `watch-pr` | `.bdc/events/pr-events.jsonl` and action tags |
| Check harness health | `health` | `bdc doctor` output |

## Delegation Defaults

Use `core/standards/model-router.md` for role-to-model routing.

- Coding, refactors, test writing: delegate to the coding agent when the
  host supports it.
- Review and security judgment: use verification personas or the host's
  strongest review path.
- Docs, config, and behavior-rule files: the orchestrator may edit
  directly when the change is narrow.
- Read-only investigation: parallelize only when the questions are
  independent.
- Code-writing tasks: parallelize only when write scopes are disjoint.

## Prior-Art Rule

Before architecture, tool selection, or positioning decisions, search the
project's configured prior-art source if one exists. If none exists, say
that and fall back to repository docs, source files, official docs, or
web evidence as appropriate.

## Stop Conditions

Stop and return to the builder when:

- the user goal and plan conflict
- the next action is destructive or irreversible
- the plan's frozen architecture or dependency choice needs to change
- two materially different fixes failed
- verification cannot be made executable
- a required adapter, credential, or host capability is missing

## Output Contract

For non-trivial work, the final response should state:

- what route was used
- what changed
- what evidence was collected
- what remains risky or unverified
