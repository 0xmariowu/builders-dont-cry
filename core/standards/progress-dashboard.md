# Progress Dashboard

The dashboard is the builder-facing execution surface.

Required fields:

- step id
- step description
- planned role
- actual executor
- status
- duration
- result
- exception when present

Every task update must be paired with a fresh chat header in the same turn.

The actual executor should include model or tier when available. Bare labels such as `Codex`, `Claude`, or `Opus` are not enough.

Technical details belong in evidence, not the compact builder-facing progress line.
