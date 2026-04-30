# AI-Friendly Artifacts

Durable BDC outputs default to AI-first: future agents should be able to parse the artifact quickly, recover state, and continue without asking builder to reconstruct context.

Plans are the exception. Plans are written for builder and AI together, so they stay readable, reviewable, and explicit about tradeoffs. Chat is also an exception because it is primarily for builder.

## Required Shape

Use stable field names and stable ids when the artifact may be read in a later session.

| Field | Purpose |
|---|---|
| `stable id` | A durable slug, plan id, feature id, step id, handoff topic, or record key. |
| `status` | Current state such as `active`, `blocked`, `done`, `deferred`, or `superseded`. |
| `source` | The request, plan, issue, file, command, or prior artifact that justifies the record. |
| `decision` | The selected action or design choice. |
| `evidence` | Commands, logs, diff paths, test results, or artifact paths. |
| `next_action` | The exact next action a future agent should take. |
| `scope` | Files, repo, branch, worktree, feature id, or topic boundary. |
| `timestamp` | Date or full timestamp when sequence matters. |

## Rules

Do not write durable outputs as prose-only summaries. Instead, include parseable fields, exact paths, and status. Because: future agents need retrieval targets, not only narrative.

Do not hide the source of a decision. Instead, name the plan, user request, test, prior artifact, or command output that supports it. Because: unsupported conclusions cannot be audited later.

Do not use unstable section names for machine-consumed records. Instead, preserve the canonical field names from the owning skill or standard. Because: downstream tools such as `/pickup`, `/health`, and handoff readers depend on stable labels.

Do not make AI-first mean human-hostile. Instead, keep short labels and compact Markdown tables where they help builder review the record. Because: plans and handoffs are still collaboration surfaces.

## Artifact Defaults

| Artifact | Default audience | Required behavior |
|---|---|---|
| Plans | builder + AI | Preserve readable reasoning, success conditions, stop conditions, expected files, and executable verify commands. |
| Handoff files | AI-first | Preserve stable topic slug, structured session brief, constraints, pitfalls, and next action. |
| Experience notes | AI-first | Preserve tagged decisions, insights, mistakes, pitfalls, produced artifacts, and pending work. |
| Standards | AI-first | Prefer short rules, concrete anti-patterns, and source-of-truth ownership. |
| Health reports | AI-first | Preserve commands, counts, failures, scope, and changed fixtures. |
