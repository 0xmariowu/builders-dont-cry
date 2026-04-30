# Harness Local Checklist Routing

This file maps the builder plan tags and entry skills to checklist references.

## Tag Routing

| Tag | Load |
|---|---|
| `[source-driven]` | `../source-driven-development.md` when present; otherwise record official docs/source in plan evidence |
| `[security-sensitive]` | `security.md` |
| `[interface]` | `../interface-design.md` when present |
| `[adr]` | `adr-lite.md` |
| `[deprecation]` | `migration.md` |
| `[simplify-required]` | `simplification.md` |
| `[debug-required]` | `../debugging.md` when present |

Browser automation or web-content review should also load `../browser-security-boundaries.md` and `../context-trust.md`.

## Entry Routing

- `/plan`: decides tags and task sizing.
- `/execute`: executes step tags; does not invent new architecture choices inside the atomic window.
- `/verify`: reviews diff against tags, expected files, and evidence.
- `/ship`: applies readiness, rollback, size, and intent gates.
- `/health`: checks harness health; BDC release validation suite remains the backend test suite.

## Always-On Boundary

Do not inject all checklists into every session. Because: broad always-on context lowers rule adherence and increases noise.

Load the checklist only when the task tag, skill, or user request makes it relevant.
