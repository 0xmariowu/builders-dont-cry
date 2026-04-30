# Cross-Host Kernel

BDC keeps one behavior contract and projects it into Claude Code, Codex, Cursor, and future agent hosts.

The kernel exists because builders should not need to relearn safety and evidence rules each time they switch tools.

## Shared Contract

All hosts must preserve these invariants:

- Match the builder's intent before choosing a workflow.
- Use atomic plans for non-trivial work.
- Require fresh evidence before claiming completion.
- Stop instead of changing scope, architecture, dependencies, or requirements during execution.
- Keep runtime state local by default.
- Treat public release as a privacy gate.
- Prefer executable checks over assurance.
- Preserve handoff/pickup continuity without auto-loading private state.
- Preserve PR watch state and event flushing when async work exists.
- Mark degraded host behavior instead of hiding it.

## Source Of Truth

The core behavior source is:

- `core/kernel.md`
- `core/standards/`
- `core/skills/`
- `runtime/`
- `bin/bdc`

Host projection files should be thin enough to stay aligned, but not so thin that the host loses the actual behavior contract.

## Host Projections

| Host | Projection |
|---|---|
| Claude Code | `adapters/claude-code/CLAUDE.md`, `.claude/commands`, native agents, hooks |
| Codex | `adapters/codex/AGENTS.md`, skills, CLI gates |
| Cursor | `adapters/cursor/bdc.mdc`, CLI gates |

## Drift Rule

When behavior changes in one host, update the shared core or document why the difference is host-specific.

Do not silently fork safety, privacy, planning, or release rules between hosts.

## Adapter Requirements

Every adapter must answer:

- How does the host trigger BDC workflows?
- How does the host read skills or rules?
- How does the host run CLI gates?
- How does the host preserve `.bdc/` state?
- How does the host surface degraded behavior?
- How does the host prevent release or privacy bypass?

## Verification

Run projection hygiene after kernel changes:

```bash
bdc projection-hygiene .
```

Release validation also builds host dist packages and scans them for private data.
