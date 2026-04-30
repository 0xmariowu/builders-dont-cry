# Exclusions

BDC v1 targets public-safe parity for retained BDC behavior. Exclusions are explicit. Anything not listed here must be inventoried before it can be left out of the public release.

## Excluded From Core

These capabilities are intentionally outside v1/core:

- private owner-specific automation workflows
- e2b or cloud sandboxing as a user-facing core feature or bundled adapter
- VM or system-level local sandboxing as a user-facing core feature
- contributor skill generator tooling
- media extraction workflows, knowledge-graph workflows, and other domain plugins
- daily content-summary workflows
- paid route/eval regression and model-quality prompt tuning as release blockers
- session-end lesson crystallization and next-session lesson consumption
- global statusline, usage monitor, and cost surface
- private data, private paths, private project names, session logs, auth files, MCP config, cache, history, usage logs, and transcripts

## Allowed But Not Core

These may exist for maintainers or local testing, but normal users should not need them:

- e2b release validation for maintainers
- deterministic routing fixtures
- on-demand progress dashboards
- private denylist scanning through `BDC_PRIVATE_DENYLIST`

## Product Boundary

BDC is not a general automation marketplace. It is the retained product-delivery BDC:

- idea
- plan
- execute
- autoloop
- verify
- ship
- handoff
- pickup
- watch-pr
- health
- using-bdc routing

Domain plugins can be built on top later, but they should not make the core harder to install, audit, or explain.

## Privacy Boundary

Excluded private material must not appear in:

- source files
- examples
- fixtures
- generated dist
- release archives
- plugin manifests
- screenshots
- git history

Public equivalents must be synthetic, generic, and reproducible from the repository.

## Change Control

To add or remove an exclusion:

1. Update this file.
2. Update `docs/capability-matrix.md`.
3. Add or update a release check if the exclusion creates a privacy or parity risk.
4. Get explicit maintainer approval before publishing.
