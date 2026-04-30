# First-Principles Planning

Use this standard when a plan, workflow change, architecture choice, or repeated failure needs reasoning before implementation.

## Compact Pass

Write this pass inside the plan's `## Background & Judgment` section when the work is non-trivial:

| Field | Required content |
|---|---|
| Desired invariant | The property that must remain true after the change. |
| Hard constraints | Facts that cannot be negotiated during execution. |
| Removable parts | Existing process, code, docs, or ceremony that can be deleted or avoided without changing the outcome. |
| Smallest mechanism | The least complex mechanism that preserves the invariant under the constraints. |
| Attack point | The place where the chosen approach is most likely to fail if the premise is wrong. |
| Decision boundary | The point where execution must stop and return to planning instead of improvising. |

## Rules

Do not start from the current implementation shape when the user asks for a system or workflow change. Instead, state the Desired invariant first, then derive the smallest mechanism. Because: existing shape often hides accidental complexity.

Do not add hooks, scripts, or schema fields just because a behavior is important. Instead, ask whether the failure is observable and whether recovery is expensive. Because: soft judgment belongs in standards; deterministic costly failures belong in gates.

Do not treat First Principles as a philosophy paragraph. Instead, fill the compact pass with concrete constraints and failure points. Because: vague reasoning cannot guide an atomic step or reviewer.

Do not keep a step if the same outcome survives without it. Instead, list the step under Removable parts or remove it from the plan. Because: every retained mechanism becomes future BDC maintenance.

## Quick Test

A useful pass lets a reviewer answer four questions without reading the whole plan:

- What must stay true?
- What cannot change?
- What can be removed?
- Where should execution stop if evidence disagrees?
