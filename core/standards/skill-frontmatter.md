# Skill Frontmatter Standard

This standard describes the local Claude Code skill frontmatter contract for `${BDC_HOME:-$HOME/.bdc}/skills/*/SKILL.md`.

## official Claude Code frontmatter fields

Allowed top-level fields:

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

Do not add local lifecycle fields such as `status`, `replaces`, or `last_reviewed` to YAML frontmatter. Instead, put local lifecycle notes in the body or a separate registry. Because: frontmatter should stay compatible with Claude Code.

## Required fields

Every skill must have:

```yaml
---
name: example-skill
description: Use when the user asks ...
---
```

`name` must be lowercase letters, numbers, and hyphens only.

`description` must be short enough to stay useful in discovery. Local hard limit: 1024 characters.

## trigger-only discovery rules

`description` and `when_to_use` are discovery surfaces. They answer "when should Claude load this skill?"

Good:

```yaml
description: Use when the user asks to execute an approved plan step by step, run verify evidence, and commit each checked-off step through /execute.
```

Bad:

```yaml
description: This skill has six sections and first reads three files, then calls a script, then prints a dashboard.
```

Rules:

- Start with `Use when`, `Use to`, `Use for`, or an equivalent trigger phrase.
- Include user phrases, task contexts, or decision conditions.
- Do not pack workflow implementation details into the frontmatter. Instead, keep workflow steps in the body or references. Because: discovery should decide when to load the skill, not explain how to run it.
- Do not put broad catch-all triggers into specialized skills. Instead, name the specific task or user phrase. Because: broad triggers make unrelated skills load too often.
- If `when_to_use` exists, it should narrow or clarify `description`, not repeat the whole skill body.

## Skill Quality Checklist

Use this checklist when creating, reviewing, or cleaning any owned Claude Code skill.

### Frontmatter

- Keep frontmatter compatible with the official Claude Code fields above.
- Write `description` in trigger language: what the skill does + when Claude should load it.
- Use `when_to_use` only to sharpen trigger boundaries, near-misses, or user phrases.
- Do not put workflow steps, internal implementation details, lifecycle metadata, or maintenance notes in frontmatter. Instead, put them in the body or registry. Because: Claude Code discovery expects trigger metadata, not a maintenance record.

### Progressive disclosure

- Keep `SKILL.md` as the overview and execution contract.
- Move long procedures, schemas, examples, and domain-specific variants into `references/`.
- Reference every support file from `SKILL.md` with a short "read this when..." rule.
- Keep references one level deep from `SKILL.md` unless a stronger local convention exists.

### Deterministic resources

- Put repeated, fragile, or objectively checkable operations in `scripts/`.
- Test scripts by running them; do not rely on prose instructions for deterministic work.
- Explain whether a support file should be executed, read as reference, or copied as an asset.

### Rule-writing

- Use concrete action rules, not identity statements.
- Prefer `Do not <specific anti-pattern>. Instead <correct action>. Because: <reason>.`
- Give `Always` / `Never` rules a scoped trigger, exception, or boundary.
- Do not use vague caution text without naming the blocked action. Instead, state the concrete command, file class, or decision point. Because: concrete triggers are easier for the agent to recognize.

### Body anatomy

Important owned skills should converge toward this body shape:

- `# <skill name>`
- `## Overview` or `## Contract`
- `## When to Use` when trigger boundaries need more detail than frontmatter
- `## Process` or another explicit workflow section
- `## Common Rationalizations`
- `## Red Flags`
- `## Verification`
- `## References` when the skill has support files

This is advisory for existing skills and expected for new high-risk skills. Keep small utility skills short when the full anatomy would add noise.

### Common Rationalizations

`Common Rationalizations` is only enforceable when it cites a concrete incident or source.

Good sources:

- `${BDC_HOME:-$HOME/.bdc}/standards/debugging.md`
- `${BDC_HOME:-$HOME/.bdc}/experience/...`
- `${BDC_HOME:-$HOME/.bdc}/handoff/...`
- a dated incident such as `2026-04-29`
- a skill-specific anti-pattern already documented in that skill

If no incident exists, mark the entry as `hypothesis` or `advisory`.

Do not write abstract rationalizations as hard rules. Because: generic "AI might say X" lists become decorative unless tied to a real failure.

### Testing

- For important or high-risk skills, keep 2-3 realistic trigger prompts that include should-trigger and near-miss cases.

## Ownership rule

The hard gate applies to repo-owned skills under `<agent-home>`.

Out-of-core skills are not part of BDC public core. Mention categories only
when explaining exclusions; do not route public BDC work through them.

## Verification

Use:

```bash
bash ${BDC_HOME:-$HOME/.bdc}/scripts/skill-frontmatter-lint.sh --self-test
bash ${BDC_HOME:-$HOME/.bdc}/scripts/skill-frontmatter-lint.sh --owned-only
bash ${BDC_HOME:-$HOME/.bdc}/scripts/skill-frontmatter-lint.sh --report-all
```
