# Progress Dashboard

## Contract

The progress dashboard is the builder-facing execution surface. It tells a non-code-reading builder what is happening, what is blocked, and whether the work is still inside the approved plan.

It is not a log dump. It is not a replacement for evidence. It is the live state layer between the plan and the final verification report.

## Required Fields

Every active execution step must expose:

- `step_id`: the plan step id
- `step`: plain-language step description
- `planned_role`: role or model class selected during planning
- `actual_executor`: concrete agent/model/tool used
- `status`: `pending`, `in_progress`, `passed`, `failed`, `blocked`, or `skipped`
- `started_at` and `duration` when available
- `result`: one short builder-facing result
- `exception`: fallback, escalation, scope change, or degraded host state when present
- `evidence_ref`: pointer to the evidence location, not the full evidence body

The actual executor should include version, tier, or host when known. Bare labels such as `Codex`, `Claude`, `Cursor`, `Opus`, or `Sonnet` are not enough for parity-level tracing.

## Display Rules

The dashboard must be understandable without reading code.

- Use product language for the step line.
- Keep file paths, command output, commit hashes, and stack traces out of the compact row.
- Link or point to evidence instead of pasting it into the dashboard.
- Show fallback or degraded mode directly, not only in the final report.
- Keep completed steps visible until the final verify/ship summary.

## Update Cadence

Update the dashboard at these moments:

1. When execution starts, with every approved plan step registered.
2. When a step becomes active.
3. When a step finishes, fails, is skipped, or becomes blocked.
4. When a fallback executor or model is used.
5. When evidence is attached.
6. Before asking the builder for a decision.

If the host supports task/todo UI, mirror this state into that UI. If the host does not, print a compact table in chat and persist the same state under `.bdc/`.

## Evidence Boundary

The dashboard may say `tests passed` only when there is a matching evidence entry with:

- command or check name
- exit status or result
- timestamp
- target commit or working tree description
- failure notes when relevant

Without evidence, the status must be `claimed`, `unknown`, or `blocked`, not `passed`.

## Stop Conditions

Stop execution and revise the plan when:

- the active step requires work outside its approved scope
- the executor cannot attach evidence
- a fallback would materially change cost, model family, security posture, or host behavior
- the dashboard and actual plan state disagree
- more than one step is being changed without an explicit plan update

## Verification

Execution reviews should confirm that the dashboard matches the approved plan and that every `passed` step has evidence. Missing dashboard state is a workflow failure, even if the code happens to work.
