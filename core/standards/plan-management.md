# Plan Management Standards

> Extracted from global CLAUDE.md. Loaded on demand, not injected into every session.

## Plan Files

Plan files live in `.bdc/plans/`. **No root-level `plan.md`** — each plan has its own file, never overwritten.

**Naming**: `{project}-{MMDD}-{topic}.md`
- `project` = repo/project short name (e.g. `infinity`, `shared`, `worker`, `global`)
- `MMDD` = date created
- `topic` = 2-4 word English slug describing the task
- Examples: `infinity-0309-context-pipeline-refactor.md`, `worker-0225-batch-retry-logic.md`

**INDEX.md**: `.bdc/plans/INDEX.md` is the directory of all plans. When creating a plan, append a row:

```markdown
| Project | Date | File | Title | Status |
|---------|------|------|-------|--------|
| infinity | 0309 | infinity-0309-context-pipeline-refactor.md | Context pipeline refactor | active |
```

Status values:

- `active` / `active-*` = eligible for execution.
- `done` / `done (...)` = complete; not eligible.
- `superseded (...)` = replaced by another plan; not eligible.
- `deferred (...)` = intentionally postponed; not eligible.
- `abandoned (...)` = intentionally stopped; not eligible.
- `archived (...)` = reference-only; not eligible.

If `INDEX.md` contains duplicate rows for the same plan file, the **last row wins**. This lets an appended correction supersede older rows without editing historical rows. Resolver scripts should classify statuses by prefix so `done (12/12)` and `superseded (→ plan.md)` behave correctly.

**Lifecycle**:
1. Create plan file with descriptive name
2. Append entry to INDEX.md
3. Work on it — update the plan file in place
4. When done, mark status as `done` in INDEX.md

## File Structure

```
.claude/
  plans/
    INDEX.md              ← Plan directory (project, date, topic, status)
    {project}-{MMDD}-{topic}.md  ← Individual plans
  progress/
    SUMMARY.md            ← Loaded at session start, keep concise
    archive/              ← Monthly archive
  standards/              ← This directory — detailed standards (loaded on demand)
  workflows/              ← Lifecycle workflow files (loaded on demand)
```

## Path & Git Tracking (X2 decision, 2026-04-26)

**Background**: cross-model baseline (Haiku 4.5 + Opus 4.7) both showed skill description = 0/3 trigger rate. `/execute` (legacy name `/execute-plan` retired 2026-04-26) honors SKILL.md Step 7 atomic commit (code + plan flip in the same commit) for traceability / rollback / bisect. This requires plan files to be **git-tracked**, otherwise the flip stays in working tree alone with no audit trail.

**Default**: `<project>/.bdc/plans/*.md` is git-tracked; `_archive/` subdirectory stays ignored.

**.gitignore template**:

```gitignore
# Most projects (allow-by-default .gitignore that ignores .claude/):
.claude/
!.bdc/plans/
!.bdc/plans/**
.bdc/plans/_archive/

# Deny-by-default whitelist (${BDC_HOME:-$HOME/.bdc}/ itself):
!plans/
!plans/*.md
plans/_archive/
```

**Lifecycle**:

1. Create plan file in `.bdc/plans/<owner>-<MMDD>-<topic>.md` — auto git-tracked
2. Each step done → flip `- [ ]` → `- [x]` → **atomic commit** (code + plan flip in same commit, per `/execute` SKILL.md Step 7)
3. Plan fully done OR abandoned → `mv` to `.bdc/plans/_archive/` (drops out of git tracking)

**Why `_archive/` stays ignored**: archived plans are reference material, not active history. Keeping them out of git history avoids churn — the plan's full life is in git up to the point it's archived; after that it's reference-only on disk.

**Project ownership** (where each plan goes):

| Plan owner | Path | Reason |
|---|---|---|
| Project-level (modifies a specific `~/Projects/X`) | `~/Projects/X/.bdc/plans/` | Atomic commit = code (in that repo) + plan flip (in same repo) |
| BDC (modifies `${BDC_HOME:-$HOME/.bdc}/`) | `${BDC_HOME:-$HOME/.bdc}/plans/` | Same atomic property within ${BDC_HOME:-$HOME/.bdc}/ |
| Shared / global (no single owner) | `${BDC_HOME:-$HOME/.bdc}/plans/` (use `shared-` / `global-` prefix) | No project repo owns it; ${BDC_HOME:-$HOME/.bdc} is the BDC home |

**Existing-repo migration**: each repo needs a one-time `.gitignore` whitelist + initial import of active plans. Keep the rollout list in local BDC handoff state, not in the public repo.

## For Projects with BDC

Projects using BDC engineering also have `docs/exec-plans/` for durable execution plans:
- `.bdc/plans/` = session-level working plans (short-lived)
- `docs/exec-plans/` = durable project plans (version-controlled history)

A `.bdc/plans/` entry may graduate to `docs/exec-plans/active/` when it represents a significant multi-session effort.

## Planning trigger conditions

Create a plan before editing when work has any of these triggers:

- 3+ meaningful steps.
- Cross-module changes.
- Non-binary success criteria, where tests alone cannot say whether the result is right.
- Interface contract changes, including APIs, CLI flags, file formats, schemas, hooks, or skill/agent contracts.

These triggers apply even when the user did not explicitly ask for a plan.

## Exec-Plan Format

Naming: `{project}-{MMDD}-{topic}.md` (same convention as session plans)

Location: `docs/exec-plans/active/` → `completed/` when done.

Required top-level sections for new executable plans:

- `## Spec 0`
- `## Goal`
- `## Background & Judgment`
- `## Assumptions`
- `## Alternatives Considered`
- `## Task Sizing`
- `## Delivery Plan`
- `## Commit Policy`
- `## Success Conditions`
- `## Falsification / Stop Conditions`
- `## Features`
- `## Decision Log`
- `## Open Questions`

Conditionally required table:

- `## Per-step oracle_source` is required when the plan contains any coding/test step. Each coding/test step must have one row keyed by combined step id (`F001.S1`) and one backtick-wrapped external source for the expected behavior. Valid sources include a user request, bug report, spec, prior implementation, fixture, public documentation, or another concrete artifact outside the implementing agent's judgment. Empty values, "none", "TBD", and "inferred from implementation" are invalid.

- `## Per-step stop conditions` is required for coding steps in `atomic-plan-core-v1` plans. Also add rows for security, migration, and interface-risk steps when a false premise would make continuing unsafe. Each row uses the same combined step id (`F001.S1`) and says exactly what should stop execution or return to planning.

`## Background & Judgment` must include two explicit subsections for new executable plans:

- `Frozen decisions:` choices that are complete before execution, including dependency, architecture, model-route, and safety-scope choices. `/execute` must not reopen these choices inside an atomic execution window.
- `Deferred decisions:` choices intentionally left out of this plan. Execution may stop and return to planning if a deferred decision becomes required.

`## Spec 0` states the objective, boundaries, success criteria, non-goals, and open questions before step design begins.

`## Task Sizing` assigns each step `XS`, `S`, `M`, or `L`.

- `XS`: one file or one small docs/config change.
- `S`: one production file/function plus at most one directly paired test file.
- `M`: one vertical slice, multiple files but one behavior.
- `L`: too large for one normal step; split unless the row explicitly says `Why not split`.

`## Delivery Plan` states local phases, checkpoints, and exact-path execution requirements when plan discovery is ambiguous. For local-only work, write local phases instead of PR split.

`## Commit Policy` states the default `1 Step = 1 commit + checkbox flip` rule and lists any exceptions. Empty exception lists should say `none`.

`## Success Conditions` states what observable evidence proves each feature or phase worked.

`## Falsification / Stop Conditions` states when execution must stop or return to planning. It is not a second verify list; it is the boundary for false premises, unsafe behavior, or scope drift.

### Role Label Convention

Each Step ends with `— <role>` to mark the executor. **Plans specify role only, never a specific model version** (model upgrades only touch `${BDC_HOME:-$HOME/.bdc}/standards/model-router.md`; plans stay permanent). The execution-time display contract (the `▶` chat line shown to builder) is defined in `model-router.md § Display Contract` — do not duplicate it here.

7 fixed roles (based on empirical 30-day commit verb data: fix 22 / chore 19 / docs 14 / feat 8):

| Role | Use case | Executor |
|---|---|---|
| `orchestration` | Orchestrate / build / test / commit / plan adjustments / minor typos | Executor: see `model-router.md` |
| `review` | Final code / plan review | Executor: see `model-router.md` |
| `coding` | New features / refactor / bug fix / test code / CI workflow | Executor: see `model-router.md` |
| `chore` | Version bump / cleanup / migration / wait for CI | Executor: see `model-router.md` |
| `docs` | CHANGELOG / README / spec md / SKILL.md | Executor: see `model-router.md` |
| `research` | Research / large-file reading / competitive analysis | Executor: see `model-router.md` |
| `batch` | Concurrency ≥ 10 / batch scoring / translation | Executor: see `model-router.md` |

**Format requirement**: `- [ ] <action> ← verify: <cmd> — <role>` (em dash `—` as separator, role at the end, one space on each side).

### Sub-skill Tags

Tags appear in the step description before `← verify:`.

Format:

```markdown
- [ ] S1: Update SDK call [source-driven] ← verify: pytest tests/test_sdk.py -q — coding
```

Allowed tags:

| Tag | Use when |
|---|---|
| `[source-driven]` | framework / library / SDK API or current docs required |
| `[security-sensitive]` | auth / token / PII / secrets / SQL / shell exec / sanitization |
| `[interface]` | public API / protocol / schema / module boundary |
| `[adr]` | architecture decision should be recorded |
| `[deprecation]` | removing / replacing / migrating old API, module, or data |
| `[simplify-required]` | complexity or refactor warrants a simplification pass |
| `[debug-required]` | added after verify failure; normally not written by `/plan` |

Rules:

- Do not invent ad hoc tags. Because: `/execute`, `/verify`, `/ship`, and plan lint route behavior from this whitelist.
- Do not put tags after `← verify:`. Because: the verify command must stay executable and free of routing metadata.
- Coding steps with no tags are allowed but advisory. Because: old plans remain compatible, but new plans should make routing explicit.

**Examples**:
```
- [ ] 加 AuthToken type [security-sensitive] ← verify: pytest tests/unit/test_auth_token.py -x -q — coding
- [ ] Bump v1.1.1 + CHANGELOG ← verify: grep -q "1.1.1" CHANGELOG.md — docs
- [ ] 删旧的 model-capabilities.md [deprecation] ← verify: ! test -f model-capabilities.md — chore
```

### Structure

```markdown
# {Plan Title}

> Target root: {absolute path to the repo root where this plan's code changes will land}

## Goal
{1-2 sentences}

## Features

### F001: {feature name} — todo

#### Steps
- [ ] S1: {what to do} ← verify: {how}
- [ ] S2: {what to do} ← verify: {how}
- [ ] S3: {what to do}（depends: S1+S2）← verify: {how}

### F002: {feature name} — todo

#### Steps
- [ ] S1: {what to do} ← verify: {how}

## Decision Log
- YYYY-MM-DD: {decision and reasoning}

## Open Questions
- {question}
```

### Required field: `> Target root:` (v8 Bug 3)

**Every plan MUST include a `> Target root: <absolute path>` line near the top, before the first `## ` heading.** This is the repo root where the plan's code changes will land. Examples:
- `> Target root: <repo>`
- `> Target root: <agent-home>` (for BDC self-modification)
- `> Target root: <repo>`

`/execute` reads this via `bash ${BDC_HOME:-$HOME/.bdc}/scripts/step-packet.sh read --plan <plan>` to scope step packets and Codex `-C` invocations. Path must be resolvable by `git -C <path> rev-parse --show-toplevel`.

**Parser rule** (step-packet.sh extract_target_root): only the first `> Target root:` line in the **plan-top region** (above the first `## ` heading) is recognized. Example rows inside `## ` sections are intentionally NOT picked up — this lets the file mention `> Target root:` in spec/example markdown without polluting parsing.

`plan-lint.sh` enforces this field's presence and resolvability.

**Step = 1 verification/checkoff unit and normally 1 commit.** The commit includes allowed production/test/doc changes plus the plan checkbox flip in the same commit (atomic). If multiple commits are unavoidable for one Step, do not check off the Step until all commits pass verify. See Rule 8.

### Combined Step ID format (v8 P0#2)

When a step is referenced **outside its own Feature block** — in commit messages, evidence JSONL events, packet schemas, scope-check tooling, /execute dispatch logs, etc. — use the **combined step ID** form `<feature_id>.<step_id>`:

- `feature_id` = `F` + zero-padded 3-digit number (`F001`, `F002`, …, `F042`)
- `step_id` = `S` + 1-or-2-digit number (`S1`, `S2`, …, `S12`)
- Combined: `F001.S1`, `F002.S3`, `F042.S12`

**Examples**:
- ✅ `F001.S2` — packet field, evidence event, commit message subject
- ❌ `F1.S2` — incomplete (feature id not zero-padded)
- ❌ `S2` — ambiguous when crossing Feature boundary

The bare `S1` form is only valid **inside its own `### F00N: …` Feature block**, where the Feature header provides context. Anywhere else (Per-step expected_files table / oracle_source table / falsify table / packet JSON / evidence JSONL), use `F00N.SN` zero-padded form.

### Status markers

- `— todo` = not started
- `— doing` = in progress
- `— done` = complete and verified

### User annotations

User can add comments anywhere with `v {comment}`. Agent must read and respect these as requirements.

## Format Rules

Eight rules governing how exec-plans are written and delivered. These are **system-level** — apply to all projects.

### 1. Two-reader principle

Exec-plan is for human review (plain English for the user + checkboxes); feature-list.json is for agent execution (JSON + passes). These two files have distinct roles — do not conflate them.

**Why:** [Anthropic] "Structured progress files" are for agents; exec-plans are for user approval. Their formats differ.

### 2. Verification steps use `- [ ]`

Each feature's verification steps use `- [ ]` checkboxes. Agent checks `- [x]` after completing verification. **Skipping verification and checking directly is not allowed.**

**Why:** [Anthropic] "passes" principle — checking a box means "I have verified this passes", not "I did this".

### 3. Descriptions in plain English for user review

Feature descriptions and Why sections are written in plain English (short sentences, no jargon-stacking, no walls of text) so the user can read and annotate them directly. Technical paths (code paths, variable names, commands) stay in English as well — keep them inline as code spans.

**Why:** Plans are AI-friendly data — grep, agent dispatch, and reviewer agents all work better in English. Plain English (not formal/academic English) keeps the plan readable during user review.

### 4. Give user the file path immediately after writing

After creating or updating an exec-plan, the first action is to give the user the full file path so they can open it and add annotations.

**Why:** The plan file is the medium for user review and annotation. Not providing the path = not delivering.

### 5. Anthropic principle: agents do not modify requirements

Agents may only change passes / checkbox state. They may not change requirement descriptions or verification steps. If a problem with the plan is found during execution, report it to the user — do not self-modify.

**Why:** [Anthropic] The requirements section of a feature list is a contract approved by the user. Unilateral agent modification = bypassing approval.

### 6. Reviewer sign-off

Before issuing a plan, run it through feature-dev:code-reviewer. Checks: contradictions, missing dependencies, over-engineering, verifiability of test steps. Review findings are appended to the plan's decision log.

**Why:** The plan is the highest-leverage document — one wrong plan wastes an entire execution session. [Boris Tane]

### 7. Iteration protocol

1. Issue draft → give user file path
2. User annotates with `v {comment}` → agent adjusts
3. **Unconfirmed items at the top, confirmed items at the bottom** — lets the user locate open items quickly
4. Repeat 1-3 rounds until all items confirmed → lock and execute

**Why:** Users need to quickly find what is not yet confirmed. Mixed together = must read the entire document every time.

### 8. Atomic decomposition

Each feature must be broken into decoupled sub-steps (Steps).

**Hard limit on "atomic" (mechanical standard, no judgment required):**

> **1 Step = at most one production file/function. If the Step changes behavior, the same Step may also modify exactly one directly paired test file (e.g. `auth.py` + `tests/unit/test_auth.py`). Anything beyond that — second production file, second test file, sibling refactor, helper extraction — must split into a separate Step.**

This relaxes the older "2 files = must split" wording, which contradicted the test-bundling rule below ("when adding a function, tests must be in the same Step"). The pairing must be **direct** — `<module>.py` paired with `tests/.../test_<module>.py`, not "any two files that touch the same feature".

**verify must be an executable command, not a description:**

> **Every Step must have `← verify: <command>`, and the command must be directly runnable in the terminal (pytest / grep / exit code). If you cannot write the command, the step is too large or too vague — keep splitting.**

Complete rules:

1. **One step = one production file/function (+ optional one paired test file)** — not "one logical unit"; the boundary is physical. Paired test = test file that lives at the conventional matching path for that production file.
2. **verify is a command, not a description** — `pytest tests/unit/test_foo.py -x -q` ✅ / `check function returns correctly` ❌
3. **Step normally maps to 1 commit** — atomic over production/test/doc changes + plan checkbox flip; multi-commit only if unavoidable, and the Step stays unchecked until all commits pass verify
4. **Mark dependencies explicitly** — write `depends: S1+S2`; if something cannot be verified independently, bundle and annotate
5. **Declare granularity at plan header** — each plan file starts with `> Granularity: each Step = at most one production file/function (+ at most one directly paired test file). Independently verifiable.`

**Why:** Atomic = easy to verify + easy to trace + easy to revert. A large step with a bug takes ages to diagnose; a small step can be bisected immediately. "Can be committed independently" is too subjective; "1 file or 1 function" is a mechanical standard with no ambiguity.

**Execution flow** (per step):
```
write code → write tests → run verify command → all pass → commit code → commit tests → (if docs) commit docs → check ✅
```

**Rule 8 override for `/execute` intra-step TDD:** skills that implement test-first mini-cycles may use `write RED test → see assertion-level RED → write implementation → see GREEN` inside one Step. The commit-boundary atomicity still applies: the Step is not complete until code/test/doc changes, verify evidence, and the plan checkbox flip are committed as the Step's atomic unit.

**Anti-patterns:**
- ❌ `implement user auth` — too large, mixes type, logic, and wiring; cannot be independently reverted
- ❌ `S1: add AuthToken type + wire middleware ← verify: manually test login` — changed 2 things + verify is not a command
- ✅ `S1: add AuthToken type ← verify: pytest tests/unit/test_auth_token.py -x -q`
- ✅ `S2: wire middleware (depends: S1) ← verify: pytest tests/integration/test_middleware.py -x -q`

**For Steps that add new code logic, verify must be a test runner:**

> When adding a function, class, or file, the verify command must be `pytest` / `npm test` / `xcodebuild test`; tests are included in the same Step (code + tests delivered together). Split into a separate test Step only when the test volume is large enough to warrant independent tracking.

- ❌ `S1: add load_experience_summary() ← verify: grep "def load_experience" loader.py` — grep does not prove the logic is correct
- ✅ `S1: add load_experience_summary() + unit tests ← verify: pytest tests/unit/test_loader.py -x -q`

Exception: pure config changes (json/yaml/env), pure documentation changes, pure dead-code removal — grep/exit code verify is acceptable.

**Self-check** (run through before issuing a plan):
1. How many production files does this Step change? > 1 → split. (1 production file + 1 directly paired test file is allowed — see hard limit above.)
2. Is verify a terminal command? No → rewrite
3. Does a Step that adds new code logic have a corresponding test? No → add it
4. Are dependencies on other Steps annotated? No → add them

### Session separation rule

<!-- rule-lint: example-start -->
[Hashimoto] "For vague requests, split the work into separate planning vs. execution sessions."
[Boris Tane] "Never let agents write code until you've reviewed and approved a written plan."
<!-- rule-lint: example-end -->

- **Planning session**: produce the exec-plan, get user approval, STOP. No code.
- **Execution session**: read approved plan, execute depth-first, update status after each feature.

### Shift handoff

[Anthropic] "Structured progress files that let a new agent quickly understand the state of work."

When a new session starts mid-execution:
1. Read the exec-plan in `docs/exec-plans/active/`
2. Find the first feature marked `— todo` or `— doing`
3. Continue from there
4. Read user annotations for any direction changes
