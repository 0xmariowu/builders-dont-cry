# Rule Writing Standard

## Contract

Use this for generated Markdown rules in host projections, skills, standards, commands, and prompt files. Hook and script code is out of scope, but scripts that emit rules should follow this standard.

Rules exist to change agent behavior at the moment of action. A rule that sounds wise but does not block or trigger a concrete behavior is not enough.

## Golden Formula

Write behavioral rules as:

```text
Do not [anti-pattern]. Instead [correct action]. Because: [reason].
```

Concrete anti-patterns match the agent's next action. Vague identity or caution language does not.

## Good Rule Shape

A strong BDC rule usually includes:

- trigger: when this rule applies
- action: what the agent should do
- boundary: what is forbidden or requires approval
- reason: why the boundary exists
- exception: when the rule should not fire
- evidence: what proves compliance

## Boundaries

- Do not write vague caution rules. Instead name the blocked command or decision point. Because: the agent needs a detectable boundary.
- Do not write identity rules that describe what the agent supposedly is. Instead write the action to run or check. Because: identity text does not tell the agent what to do next.
- Do not use `Always` or `Never` without an exception, trigger, or boundary. Instead include `Exception:`, `Unless`, or a scoped condition. Because: absolute rules overfire at edge cases.
- Do not omit the reason for a rule. Instead add a short `Because:` clause. Because: reasons help the agent choose the right rule when rules collide.
- Do not hide release, privacy, or destructive-operation boundaries in prose. Instead make them explicit stop conditions. Because: those are the failures BDC is designed to prevent.

## Examples

Weak:

```text
Be careful with release artifacts.
```

Strong:

```text
Do not publish a release artifact before scanning source, dist, archive, and git history. Instead run the release artifact scan and attach the result. Because: private data can enter generated output after source files look clean.
```

Weak:

```text
You are a careful planner.
```

Strong:

```text
Do not write a non-trivial plan before reading relevant files and checking prior art. Instead record the checked sources in the plan. Because: unread files make the plan guess at constraints.
```

## Collision Handling

When two rules conflict, apply this priority:

1. User safety and explicit builder approval.
2. Privacy and secret protection.
3. Release and destructive-operation gates.
4. Approved plan scope.
5. Host-specific workflow details.
6. Style and formatting preferences.

If priority does not resolve the conflict, stop and ask the builder.

## Lint Policy

`core/scripts/rule-lint.sh` warns on weak rule patterns in BDC-owned Markdown files. Treat warnings as design feedback unless the release gate marks them hard failures.

Reviewers should reject rules that cannot be tested, observed, or tied to a workflow decision.
