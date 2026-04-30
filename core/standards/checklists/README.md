# Checklist Pack

This directory contains on-demand checklist references for the builder's Claude Code harness.

## Upstream Source

- Repository: `https://github.com/addyosmani/agent-skills`
- Local clone studied: `/tmp/agent-skills-study`
- Commit: `19e49a094d79540e635b107cb3490926ddeac7a3`
- License: MIT, Copyright (c) 2025 Addy Osmani

## Imported Checklists

| Local file | Upstream file | Use when |
|---|---|---|
| `testing-patterns.md` | `references/testing-patterns.md` | test design, assertions, mocking, E2E patterns |
| `security.md` | `references/security-checklist.md` | auth, secrets, input validation, headers, dependency risk |
| `performance.md` | `references/performance-checklist.md` | web performance, backend hot paths, measurement |
| `accessibility.md` | `references/accessibility-checklist.md` | UI keyboard, screen reader, ARIA, WCAG checks |
| `orchestration.md` | `references/orchestration-patterns.md` | adding slash commands, fan-out, reviewer orchestration |

## Local Adaptation Policy

Do not silently rewrite upstream checklist text. Because: future refreshes need a clear diff against upstream.

Put the builder-specific rules in local overlay files:

- `migration.md`
- `adr-lite.md`
- `simplification.md`
- `harness-local-rules.md`

Hard gates live in scripts and skills, not in these checklists. These files are loaded on demand by plan tags, `/execute`, `/verify`, `/ship`, or `/health`.
