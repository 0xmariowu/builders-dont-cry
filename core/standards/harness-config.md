# ${BDC_HOME:-$HOME/.bdc} BDC Configuration

> Claude Code BDC: hooks, standards, scripts, plugins, session state.
> Behavioral rules live in `${BDC_HOME:-$HOME/.bdc}/CLAUDE.md`. This file documents the infrastructure directory only.

## What You Can Do

- Read and modify `settings.json` (hooks, permissions, plugins)
- Read and modify `settings.local.json` (user-scoped overrides, MCP permissions)
- Read and modify files in `standards/` (operational standards)
- Read and modify files in `scripts/` (hook scripts)
- Read `projects/` (per-directory memory, managed by the auto-memory system)

Don't manually edit: `history.jsonl`, `statsig-cache.json`, plugin cache. Instead, let Claude Code runtime manage them. Because: hand edits can corrupt runtime state and cached plugin metadata.

## Session Checklist

1. If configuring hooks or permissions -> read `settings.json`
2. If understanding agent routing -> read `standards/dispatch.md`
3. If writing plans -> read `standards/plan-management.md`
4. If checking AI-friendly compliance -> read `standards/ai-friendly-artifacts.md`
5. If debugging a hook -> read the script in `scripts/` + check `settings.json` for its trigger

## Key Files

| File | Purpose |
|------|---------|
| `settings.json` | Hooks, permissions, plugins, env vars |
| `settings.local.json` | User-scoped permission overrides (not in git) |
| `standards/dispatch.md` | Agent routing table: which agent handles what |
| `standards/plan-management.md` | Plan file format and lifecycle |
| `standards/BDC-config.md` | This BDC infrastructure map |
| `standards/ai-friendly-artifacts.md` | Directory compliance standard (4 files + 3 rules) |
| `scripts/orchestrator.sh` | SessionStart: cleanup + handoff + health check |
| `scripts/push-gate.sh` | PreToolUse: review required before push |
| `scripts/post-edit-combined.js` | PostToolUse: format + typecheck + debug-statement warn |

## Truth Hierarchy

`settings.json` is the source of truth for hook configuration. `standards/*.md` documents explain the design intent. When they disagree, `settings.json` is what actually runs.

## Skills

BDC core contains only product-delivery harness skills. Domain-specific
integrations, content pipelines, and contributor tooling are outside the public
core.
