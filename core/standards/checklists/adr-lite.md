# ADR Lite

Local the builder harness overlay. Use with `[adr]` when a change makes an architecture, storage, protocol, model-routing, or safety-boundary decision that future sessions will need to remember.

## Write an ADR When

- Two reasonable approaches exist and the chosen one affects future work.
- The decision changes an interface, schema, hook, or skill contract.
- The decision accepts a tradeoff that a future agent may try to undo.
- The decision explains why something intentionally was not automated.

## Minimum Record

```markdown
## Decision
<what was chosen>

## Context
<facts that made this decision necessary>

## Alternatives
- <option>: <why not>

## Consequences
- <benefit>
- <cost / risk>

## Review Trigger
Revisit if <specific condition>.
```

## Do Not

- Do not write ADRs for obvious one-line choices. Because: noise makes the real decisions harder to find.
- Do not bury a decision only in a chat transcript. Because: future harness sessions start from files, not memory.
