# Prior-Art Check

## Contract

Before BDC writes a non-trivial plan, it must check available project-safe prior art. Prior art means existing project docs, plans, handoffs, issues, fixtures, tests, release notes, or explicitly configured local knowledge that can change the plan.

This check exists to stop the agent from re-inventing architecture, ignoring old decisions, or asking the builder questions that the project has already answered.

## When Required

Run a prior-art check when the request involves:

- a plan with more than one implementation step
- architecture, data model, routing, auth, payments, security, deployment, or public API behavior
- resuming work after a session break
- changing a workflow, skill, standard, hook, or release gate
- fixing a bug where an existing test, issue, or handoff may describe expected behavior

For a tiny spelling change or single-file documentation edit, record `not_needed` with the reason.

## Source Order

Use the first available public-safe sources in this order:

1. Current repository docs, tests, scripts, fixtures, and committed plans.
2. Project-local runtime state under `.bdc/`, especially handoffs, active plans, PR watch events, and evidence logs.
3. Public issue, PR, CI, or release artifacts provided by the builder.
4. Project-configured safe knowledge paths from BDC config.

If a configured source does not exist, record `not_configured`. Do not pretend a search happened.

## Privacy Boundary

Private notes can inform local work only when the builder has configured them for this project. They must not be copied into public artifacts.

Never write these into public plans, handoffs, PR bodies, examples, or fixtures:

- private absolute paths
- private project names
- session transcripts
- auth or MCP config
- usage logs
- private memory or note names
- real PR, issue, or CI URLs unless they are intentionally public examples

Summarize the decision without leaking the source.

## Required Output

The planning agent must produce a compact prior-art block:

```text
Prior art:
- repo docs/tests: checked <paths or glob summary>
- runtime state: checked <.bdc source or not_configured>
- external source: <url/name or none provided>
- relevant decisions: <1-5 bullets>
- conflicts: <none or conflict summary>
```

If nothing useful is found, say `no relevant prior art found` and name what was checked.

## Stop Conditions

Stop and ask the builder before planning when:

- two trusted sources disagree about the goal or constraints
- a prior decision blocks the requested direction
- expected behavior cannot be found and implementation would guess product requirements
- the only available source is private and publishing would require quoting it
- the project config points to a missing required source

## Common Failure Modes

- Reading only `README.md` and calling it prior art.
- Treating old handoff notes as still true without checking current files.
- Copying private notes into public docs.
- Using prior art to overrule a newer explicit builder instruction without calling out the conflict.
- Asking the builder to repeat context that exists in project-safe artifacts.

## Verification

Plans that required prior-art checking must include the prior-art block. Reviewers should reject plans that say "checked docs" without naming concrete sources or `not_configured`.
