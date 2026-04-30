# Rule Writing Standard

Use this for generated MD rules in `CLAUDE.md`, `SKILL.md`, standards, and prompt files. Hook and script code is out of scope.

## Golden Formula

Write behavioral rules as:

`Don't [anti-pattern]. Instead [correct action]. Because: [reason].`

Why: concrete anti-patterns match the agent's next action. Vague identity or caution language does not.

## Boundaries

- Don't write vague caution rules. Instead name the blocked command or decision point. Because: the agent needs a detectable boundary.
- Don't write identity rules that describe what the agent supposedly is. Instead write the action to run or check. Because: identity text does not tell the agent what to do next.
- Don't use `ALWAYS`, `Always`, `NEVER`, or `Never` without an exception or boundary. Instead include `Exception:`, `Unless`, or a scoped trigger. Because: absolute rules overfire at edge cases.
- Don't omit the reason for a rule. Instead add a short `Because:` clause. Because: reasons help the agent choose the right rule when rules collide.

## Lint Policy

`rule-lint.sh --advisory` warns on these patterns in owned MD files. It is advisory first, not a hard gate.
