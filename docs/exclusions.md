# Exclusions

BDC v1 targets public-safe parity for retained harness behavior. These capabilities are intentionally outside v1/core:

- private owner-specific automation workflows.
- e2b or cloud sandboxing as a user-facing core feature or bundled adapter.
- VM or system-level local sandboxing as a user-facing core feature.
- contributor skill generator tooling.
- media extraction workflows, knowledge-graph workflows, and other domain plugins.
- daily digest workflows.
- paid route/eval regression and model-quality prompt tuning as release blockers.
- session-end lesson crystallization and next-session lesson consumption.
- global statusline, usage monitor, and cost surface.
- private data, private paths, private project names, session logs, auth files, MCP config, cache, history, usage logs, and transcripts.

Allowed but not core:

- e2b release validation for maintainers. This is a final pre-release test environment, not a normal user dependency.
- deterministic routing fixtures. These are local contract tests, not paid model-quality evals.
- on-demand progress dashboards. These are workflow artifacts, not global usage or cost surfaces.

Anything not listed here must be inventoried before it can be excluded.
