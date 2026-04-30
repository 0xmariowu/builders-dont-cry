# First-Principles Planning

Use this standard when a plan, workflow change, architecture choice, or repeated failure needs reasoning before implementation.

## Contract

Do not start from the current implementation shape when the builder asks for a system, workflow, or architecture change. Instead, state the desired invariant first, then derive the smallest mechanism. Because: existing shape often hides accidental complexity.

## Compact Pass

Write this pass inside the plan when the work is non-trivial:

| Field | Required content |
|---|---|
| Desired invariant | The property that must remain true after the change |
| Hard constraints | Facts that cannot be negotiated during execution |
| Removable parts | Process, code, docs, or ceremony that can be deleted or avoided |
| Smallest mechanism | The least complex mechanism that preserves the invariant |
| Attack point | Where the approach is most likely to fail if the premise is wrong |
| Decision boundary | Where execution must stop and return to planning |

## Rules

- Do not add hooks, scripts, schema fields, or commands just because a behavior is important. Instead, ask whether the same outcome can be achieved with an existing gate. Because: every retained mechanism becomes future maintenance.
- Do not write generic philosophy text. Instead, make each field specific enough to guide one plan or review.
- Do not keep a step if the same outcome survives without it. Instead, remove it or list it under removable parts.
- Do not use first-principles as permission to ignore local code. Read current state before deriving a mechanism.

## Stop Conditions

- Stop if the desired invariant is vague.
- Stop if the plan cannot name the attack point.
- Stop if the decision boundary is missing.
- Stop if the smallest mechanism still changes unrelated surfaces.

## Runtime Gate

Use:

```bash
bdc plan first-principles <plan>
```
