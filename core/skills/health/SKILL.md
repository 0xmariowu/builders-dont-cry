---
name: health
description: Use when builder invokes /health, asks to check BDC health, asks whether the installed BDC harness is stable, or asks for a no-spend local BDC verification.
when_to_use: Use for BDC health checks. Do not use for normal project tests, GitHub CI, or application-specific build failures unless the question is about the BDC itself.
argument-hint: "[--quick|--baseline|--maintainer]"
user-invocable: true
disable-model-invocation: true
allowed-tools:
  - Bash
---

# /health — BDC Health

Run the executable health checker. Do not judge BDC health from memory.

`/health` is the only user-facing BDC health entrypoint. It runs local deterministic checks by default. Remote sandbox validation is a maintainer release gate, not a separate user-facing skill.

## Default

If builder invokes `/health` with no argument, run:

```bash
bash ${BDC_HOME:-$HOME/.bdc}/scripts/hook-health-check.sh
```

Report:

- whether the command passed
- hook install status
- missing script or projection warnings
- whether the result is local quick health or maintainer release evidence

## Arguments

| Argument | Action |
|---|---|
| `--quick` | Run `hook-health-check.sh`. Local only, no remote spend. |
| `--baseline` | Run the local release baseline if available: `tests/e2b/run-all.sh --offline` from the source repo, otherwise run `hook-health-check.sh`. |
| `--maintainer` | Confirm the builder explicitly requested remote maintainer validation, then run the repo's remote validation command if the source repo is available and credentials are set. |

## Rules

- Do not run remote maintainer validation from a vague health-check request. Instead run `--quick`. Because: remote validation may spend API budget.
- Do not turn a quick-health pass into a release-grade green claim. Instead say whether the current result is local quick health or maintainer release evidence. Because: quick health and release validation answer different questions.
- Do not hide baseline warnings. Instead quote the warning line and explain the operational meaning in one sentence.

## Verification

- `/health --quick` must run `hook-health-check.sh`.
- `/health --baseline` must run local-only baseline checks when the source repo is available.
- `/health --maintainer` requires explicit remote validation approval.

## Red Flags

- A response judges BDC health from memory.
- A quick-health pass is described as release-grade green.
- Remote maintainer validation is treated as a separate user-facing skill.

## Common Rationalizations

| Rationalization | Response |
|---|---|
| "The last release gate was green, so current health is green." | Do not collapse the facts. Run the current health command and report fresh evidence. |
| "Just run the expensive sandbox sweep to be sure." | Do not from a vague health request. `/health --quick` is the default no-spend gate; remote validation requires explicit approval. |
