---
name: health
description: Use when the builder invokes /health, asks to check BDC harness health, asks whether the installed agent harness is stable, or asks for a no-spend local harness verification.
when_to_use: Use for harness health checks. Do not use for normal project tests, GitHub CI, or application-specific build failures unless the question is about the harness itself.
argument-hint: "[--quick|--baseline|--mock|--massive]"
user-invocable: true
disable-model-invocation: true
allowed-tools:
  - Bash
---

# /health — Harness Health

Run the executable health checker. Do not judge harness health from memory.

`/health` is the user-facing harness health entrypoint. It is intentionally local and no-spend by default.

## Default

If the builder invokes `/health` with no argument, run:

```bash
bdc doctor
```

Report:

- whether the command passed
- missing required files
- degraded host features, such as missing GitHub CLI
- the `mode quick-no-spend` line

## Arguments

| Argument | Action |
|---|---|
| no argument | Run `bdc doctor`. Local only, no remote calls and no paid model calls. |
| `--quick` | Treat as no argument and run `bdc doctor`. |
| release-grade check | Run the repository release gates from `tests/smoke.sh` instead of inventing a health verdict. |

## Rules

- Do not run remote validation or paid model calls from a vague health-check request. Instead run `bdc doctor`. Because: `/health` is the no-spend local gate.
- Do not turn a quick-health pass into a release-grade green claim. Instead say that release readiness requires the full smoke and release-artifact gates. Because: doctor and release gates answer different questions.
- Do not hide degraded host warnings. Quote the warning line and explain the operational meaning in one sentence.

## Verification

- `/health` must run `bdc doctor`.
- The output must include `mode quick-no-spend`.
- Release-grade claims must cite `tests/smoke.sh` or equivalent release evidence.

## Red Flags

- A response judges harness health from memory.
- A quick-health pass is described as release-grade green.
- A non-existent private health gate is treated as a separate user-facing skill.

## Common Rationalizations

| Rationalization | Response |
|---|---|
| "Doctor passed, so this release is safe." | Do not collapse the facts. Doctor proves local harness shape; release readiness also needs smoke, artifact scan, and any project-specific checks. |
| "Just run the expensive remote sweep to be sure." | Do not from a vague health request. `/health` is the no-spend gate; remote validation belongs to an explicit maintainer release checklist. |
