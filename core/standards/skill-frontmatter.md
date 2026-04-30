# Skill Frontmatter Standard

BDC skills are host-readable workflow contracts. Frontmatter is the discovery surface, not the operating manual.

## Allowed Fields

Use host-compatible fields only:

- `name`
- `description`
- `when_to_use`
- `argument-hint`
- `arguments`
- `disable-model-invocation`
- `user-invocable`
- `allowed-tools`
- `model`
- `effort`
- `context`
- `agent`
- `hooks`
- `paths`
- `shell`

Do not add lifecycle fields such as `status`, `replaces`, or `last_reviewed` to YAML frontmatter. Instead, put maintenance notes in the body or in docs. Because: host discovery expects trigger metadata, not a maintenance registry.

## Required Fields

Every BDC skill must have:

```yaml
---
name: example-skill
description: Use when the builder asks ...
---
```

`name` must be lowercase letters, numbers, and hyphens only.

`description` should start with `Use when`, `Use to`, `Use for`, or equivalent trigger language. It should describe when to load the skill, not how to execute every step.

## Skill Body Anatomy

Important skills should converge toward this shape:

- `# <skill name>`
- `## Contract`
- `## When to Use` when trigger boundaries need detail
- `## Process`
- `## Evidence Required`
- `## Stop Conditions`
- `## Common Rationalizations`
- `## Red Flags`
- `## Verification`
- `## References` when the skill has support files

Small utility skills may stay shorter when full anatomy would add noise.

## Quality Rules

- Keep `SKILL.md` as the overview and execution contract.
- Move long examples, schemas, and variants into `references/`.
- Put repeated or objectively checkable operations in scripts.
- Do not use broad catch-all triggers in specialized skills. Because: broad triggers make unrelated skills load too often.
- Do not put implementation detail in frontmatter. Because: discovery should decide whether to load, not perform the workflow.
