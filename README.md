# Builders Don't Cry

**Cry less. Ship more.**

Turn AI-written code into shippable products.

Builders Don't Cry (BDC) is a proof-driven agent harness for indie AI builders who want real products, not fragile demos.

You bring the intent. Agents do the work. BDC keeps the work bounded, evidenced, resumable, and ready to ship.

## Why This Exists

- AI writes fast, but it drifts from the goal.
- If you do not read code, you cannot tell whether the AI actually did it right.
- AI often says "done" without tests or evidence.
- Session context breaks when you come back tomorrow.
- PRs, CI, reviews, and async state go unattended.
- Small bugs turn into large rewrites.
- Halfway through a plan, AI starts reinventing the architecture.
- When it is time to ship, you are not sure whether you can trust the result.

BDC fixes the part after "AI can code."

## What BDC Gives You

1. **Idea to shipping path**  
   Shape the idea, approve an atomic plan, let agents execute, review evidence, and decide whether to ship.

2. **Autonomy without drift**  
   Agents can implement, test, fix, and continue. They cannot silently change scope, architecture, or verification gates.

3. **Trust through evidence**  
   BDC does not accept "looks good." Every meaningful step needs commands, exit codes, evidence, risks, and next actions.

4. **Protection from false finishes**  
   The worst failure is not an error. It is confident unfinished work. BDC uses plan lint, step packets, scope checks, verify gates, and ship checks to catch it.

5. **Continuity across sessions**  
   Handoff, pickup, and startup resume make tomorrow's agent know what changed, what passed, what failed, and where to continue.

6. **A real product workflow**  
   PR watch, post-merge checks, auto-remediation gates, and ship checks cover the path from local work to release decisions.

## Lifecycle

```text
idea -> plan -> execute -> verify -> watch-pr -> ship -> handoff/pickup
```

| Stage | Builder does | Agent does | BDC enforces |
|---|---|---|---|
| idea | explain the intent | shape it into a clear direction | no premature coding |
| plan | approve the plan | create atomic steps | plan lint, oracles, stop conditions |
| execute | stay out of the loop | implement and test | step packets, evidence, scope checks |
| verify | review the evidence | inspect the completed work | read-only review, `Verified HEAD` |
| watch-pr | wait for async state | monitor PR/CI/review | event dashboard, action tags |
| ship | make the final call | summarize readiness | GO/NO-GO, rollback, privacy gates |
| handoff/pickup | resume later | load selected context | no auto-loading private state |

## Install

```bash
git clone https://github.com/<org>/builders-dont-cry ~/.bdc
~/.bdc/install.sh --target auto --scope project --dry-run
~/.bdc/install.sh --target auto --scope project
```

Then run:

```bash
./.bdc/bin/bdc doctor
```

## Current Status

BDC is locally parity-complete for the retained public harness capability set.

The current repo includes plan lint, step packets, bounded autoloop, execute evidence, scope checks, deep verify fan-out, ship freshness gates, handoff/pickup/startup resume, PR watch automation, safety gates, release checks, host projections, and host plugin dist packages.

Release requires the strict parity gate, privacy scans, release artifact scan, e2b maintainer validation, reviewer approval, and explicit owner approval to publish.

Support target:

- Claude Code: full adapter target through commands, skills, projection, and CLI gates
- Codex: full adapter target through plugin manifest, skills, projection, and CLI gates
- Cursor: rules-first mode with CLI gates

## Core Commands

```bash
bdc doctor
bdc health
bdc plan lint <plan>
bdc autoloop --plan <plan>
bdc execute --plan <plan> --step <F001.S1>
bdc verify --deep
bdc ship --root <path>
bdc handoff write --topic <topic>
bdc pickup --list --human
bdc watch-pr status
bdc watch-pr daemon --once
bdc build-dist
bdc release-check
```

## Public Safety Promise

BDC is not a dump of a private dotfiles directory.

The public project must not include private paths, project names, session history, auth files, MCP config, cache, transcripts, usage logs, or real PR data. Plans, handoffs, evidence, events, and runtime state are local-only by default.

See:

- [Brand Story](docs/brand-story.md)
- [Builder Workflow](docs/builder-workflow.md)
- [Capability Matrix](docs/capability-matrix.md)
- [Compatibility](docs/compatibility.md)
- [Current Gap Audit](docs/current-gap-audit.md)
- [Exclusions](docs/exclusions.md)
- [Privacy Release Gate](docs/privacy-release-gate.md)
- [Release Definition](docs/release-definition.md)
