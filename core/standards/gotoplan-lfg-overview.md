# /plan + /execute — Plan-then-Execute Skill System

> Single-page integrator for the two skills that own the BDC's "plan → execute" workflow.
> Snapshot: 2026-04-27. Source files (skills, standards, scripts, plans) are linked by absolute path; this document does not duplicate their content — when they disagree, **the source files win**.

---

## 1. Design Philosophy

### 1.1 Why two skills, not one

`/plan` and `/execute` enforce the **session-separation rule** from `plan-management.md` § Session separation:

- **Planning session** produces an exec-plan, gets user approval, **then stops**. No code is written.
- **Execution session** reads the approved plan, walks it depth-first, and updates status after each step.

Mixing the two channels is the failure mode this system is built against — agents that "plan-and-go" silently change requirements while implementing them, and the user loses the approval gate. Two slash commands with disjoint contracts make the gate physical.

### 1.2 Trigger model

| Skill | Trigger source | Why |
|---|---|---|
| `/plan` | Slash dispatch + skill-description auto-discovery; **no hook layer** | A regex hook cannot disambiguate "let's make a plan" from "let's discuss whether to make a plan", so the 2026-04-25 trial was abandoned (4 false positives in one session — meta-discussion, doc quoting, skill-positioning Q&A, conversational "做吧"). The skill description still acts as an LLM-side hint because the LLM has full conversational context to decide; only the context-blind hook layer is removed. See `${BDC_HOME:-$HOME/.bdc}/scripts/skill-trigger-hint.sh` lines 10–15. |
| `/execute` | Slash dispatch **or** UserPromptSubmit hint hook | Execution intent has two **mechanical** AND-conditions: (a) execution-keyword regex match in the prompt, (b) at least one plan in `${BDC_HOME:-$HOME/.bdc}/plans/` has mtime <7d AND contains an unfinished `- [ ]`. Both are deterministic, so a hook is safe. See `skill-trigger-hint.sh` lines 17–69. |

### 1.3 Inviolable rules

Two rules carry the system. Everything else is implementation detail.

- **Atomicity hard limit** (`plan-management.md` § 8): **1 Step = at most one production file/function**, plus at most one directly paired test file when behavior changes. Anything more must split. Mechanical, not judgmental.
- **Iron Law** (`/execute` SKILL.md): **NO COMPLETION CLAIMS WITHOUT FRESH VERIFICATION EVIDENCE**. "Should pass / I'm confident / Codex returned success / linter passed" are all rejected — only `verify` exit 0 + observed output count.

### 1.4 Skill boundary

BDC keeps product-delivery commands in the core flow and leaves domain-specific plugins outside the public core. `/idea`, `/plan`, `/execute`, `/verify`, `/ship`, `/health`, `/handoff`, `/pickup`, `/autoloop`, and `/watch-pr` are core because they protect delivery state, evidence, and continuity.

---

## 2. The Two Skills

### 2.1 `/plan` — persist a structured plan

**Source**: `<agent-home>/skills/plan/SKILL.md` (104 lines, single file)

**Contract**: each invocation produces one file at `<project>/.bdc/plans/<proj>-<MMDD>-<topic>.md` AND spawns a reviewer for that plan, **blocking foreground**, before presenting to builder.

**6-step process** (verbatim source: SKILL.md lines 18–73):

1. **Positioning** — one sentence answer to "what is this?", confirm with builder; if unstable, stop, do not drill.
2. **Challenge premise** — state the believed problem and why; is it the right problem?
3. **Prior-art check** (parallel) — search configured prior-art sources if available, then inspect the current repo. If no prior-art source is configured, write that fact. **Write findings even if 0 results** ("no relevant prior art found").
4. **Pacing prompt** — ask Expansion / Hold / Reduction; implicit response defaults to Hold.
5. **Write to disk** — naming `{project}-{MMDD}-{topic}.md`, sections per `plan-management.md § Exec-Plan Format`, append a row to `INDEX.md`.
6. **Reviewer (blocking, foreground)** — `feature-dev:code-architect` model: opus. Append verdict to the plan's `## Decision Log`, then present the combined plan + verdict in one message. Why blocking (decision 2026-04-26): builder wants a fully-reviewed plan in hand before saying go, not "执行吗?" while the reviewer is still working.

**Anti-patterns** (hard no during `/plan`): skip prior-art check; omit verify commands; exceed atomic limit (1 production + at most 1 paired test per Step); write verify as description; write specific model versions in plans; skip reviewer review.

### 2.2 `/execute` — execute the approved plan

**Source**: `<agent-home>/skills/execute/SKILL.md` (197 lines, single file)

**Contract**: walk `- [ ]` Steps in the active plan; for each Step look up `— <role>` in the model router; dispatch; verify; commit; flip to `- [x]`; advance.

**You-don't-write-code rule**: production code (.py / .ts / .swift / etc.) MUST be dispatched. Claude Code (orchestration) only handles `.md` / `.yaml` / `.toml` / behaviour-rule files, single-line typo fixes, and Codex-2x-fail fallback.

**Per-Step loop** (11 stages, source SKILL.md lines 49–137):

1. Read next `- [ ] <action> ← verify: <cmd> — <role>`.
2. Look up `<role>` in `model-router.md`.
3. Render the **progress dashboard** — TaskCreate/TaskUpdate TodoList rows + chat header line + ▶ dispatch line. Subjects are plain text (no markdown), template:
   ```
   <step id> <step description> — <Model>/<Role> · <duration> · <result> [⚠ <exception>]
   ```
   `<Model>` MUST include version/tier (`Codex GPT-5.5`, `Opus 4.7 xhigh`); bare `Codex`/`Claude`/`Opus` rejected.
4. **Stopwatch start** — `date +%s` echoed in chat (`▶ <step> 起点 t=<epoch>`).
5. **Dispatch** (per role): coding → `codex exec -m gpt-5.5 -c model_reasoning_effort=xhigh - <<'CODEX_EOF' ...`; chore/docs → `codex exec` (default Spark); research → Agent `model: "sonnet" subagent_type: "Explore"`; batch → `mcp__lmstudio__generate`; review → `feature-dev:code-architect` opus; orchestration → handle directly.
6. Run the plan's verify command, capture output.
7. **Stopwatch end** — `date +%s` again, format `XmYs`, TaskUpdate the subject with `<duration>`.
8. exit 0 → `<result>=通过`, status → completed → next step. Otherwise → `<result>=失败`, retry once same role (`⚠ 重试 1 次`); still failing → escalate Opus (`⚠ 升级 Opus 4.7`) or report.
9. **Header echo pairing** — every TaskUpdate (status flip OR subject change) MUST be paired with a fresh `` `[N/M · X%]` · 当前 `<step>` `` echo in the same turn. Silent TaskUpdate = violation.
10. Atomic commit (code + plan flip together via `commit-commands:commit`); Edit plan `- [ ]` → `- [x]`.
11. Next Step.

**Iron Law A** — header echo pairing (above).
**Iron Law B** — every `in_progress`/`completed` subject MUST carry all 5 fields (id / desc / Model+Role / duration / result + optional exception). Empty subjects are violations (this was the broken-screenshot incident 2026-04-26).

**Hard prohibitions** (added 2026-04-26):
- Do NOT delegate `coding` role tasks to `codex:codex-rescue` — it leaves `--model` unset, silently downgrading to Spark.
- Do NOT pass prompts as double-quoted positional args to `codex exec`. zsh expands backticks / `$VAR` / `\` inside `"..."`, corrupting plan code blocks and YAML schemas. Use single-quoted heredoc + `-`. See `model-router.md` § Prompt Passing for the failure modes (0-byte output, hung Bash call, prompt with backtick contents replaced by host-command output).

---

## 3. Standards (the rule sources `/plan` + `/execute` reference)

Both skills are thin — they delegate format and dispatch to standards files. **Read these once per session; do not copy them into plans or skill output.**

| Standard | Path | Owns |
|---|---|---|
| Plan format + 8 rules | `<agent-home>/standards/plan-management.md` | Filename convention, INDEX.md, git-tracking, 7 role labels, atomic decomposition rules, two-reader principle, reviewer sign-off, iteration protocol, session separation. |
| Plan playbook (quality nudges) | `<agent-home>/standards/plan-playbook.md` | 5-step planning checklist + 3 quality rules (loaded on-demand when builder says "做计划 / 想想 / 规划一下"). |
| Model router (single source of truth) | `<agent-home>/standards/model-router.md` | Role → model mapping (7 roles), Codex three channels (`codex exec` / `mcp__codex__codex` / interactive TUI), prompt-passing heredoc rule, default `<codex-home>/config.toml` parameters, fallback policy. |
| Dispatch table | `<agent-home>/standards/dispatch.md` | User-intent → tool routing, agent-spawn preamble, prior-art check rule, push-gate protocol, review pipeline, mandatory reviewer rule. |
| Debugging corrections | `<agent-home>/standards/debugging.md` | Behavior corrections that recur — read on demand. |

**Truth hierarchy**: SKILL.md → standards. If a SKILL.md inlines a rule that contradicts a standard, the standard wins (skills are the executor view of the standards; they should be re-derivable from them).

### 3.1 Model Router — Summary (do not duplicate the source here)

**Source of truth**: `<agent-home>/standards/model-router.md`. This subsection is a **navigation summary**, not a copy. When this section and the source disagree, the source wins.

**What `/execute` actually does with it**: Step 2 of the per-step loop reads the plan's `— <role>` tag and looks it up in `model-router.md` to decide who to dispatch to (Codex / Claude / Sonnet / Qwen). Plans carry role only; the model that actually runs is resolved at execution time. Upgrading models = editing `model-router.md`; plans, skills, and CLAUDE.md all stay unchanged.

**Why this matters**: get the router wrong → coding silently routes to the wrong model, or an expensive judgment model fires on a batch task. The router prevents cost blowups and weak review separation.

**Load-bearing invariants** (these are the rules that, if violated, break `/execute` execution — full text in the source):

1. **`/execute` must read `model-router.md` once per step** to resolve role → model. No memoization across runs (the file is the upgrade hook).
2. **Plans carry role only, never model versions.** `model-router.md` controls upgrades.
3. **Display the actual model that ran**, with version/tier (`Codex GPT-5.5`, `Codex Spark xhigh`, `Opus 4.7 xhigh`). Bare `Codex` / `Claude` / `Opus` is rejected. `completed` rows are historical fact — when fallback changes the model, the displayed Model is updated to match.
4. **`codex exec` must use single-quoted heredoc + `-`.** Do not use `"<prompt>"` positional arg. zsh would expand backticks / `$VAR` / `\` and corrupt the prompt before codex starts. Three known failure modes: 0-byte output, hung Bash call, prompt with backtick contents replaced by host stdout.
5. **`coding` role must NOT route through `codex:codex-rescue`.** That subagent leaves `--model` unset → falls back to config default (Spark) → silent downgrade of GPT-5.5 work.
6. **429 / quota errors may auto-fallback to Spark; real compile/test failures must NOT silently fallback** — those go through `CLAUDE.md § Debugging` for root-cause first.

**Failure-mode references** (these tie back to § 8 of this overview):
- Bracket-form display contradiction (`▶ [<role> / <model> / <effort>]` vs. `▶ <step> · <Model>/<Role> · 业务:`) — resolved 2026-04-27 in favour of the user-friendly form. Source: `model-router.md § Display Contract`.
- `chore` / `docs` effort column wrongly written as `high` while config defaults inherit `xhigh` — corrected 2026-04-27.
- `coding/review/bug/refactor` Upgrade History phrasing was misleading (review = Opus, not Codex 5.5) — corrected 2026-04-27.

For the actual role table, three Codex channels, default config, fallback table, prompt-passing heredoc rule, and upgrade history → read `model-router.md` directly.

---

## 4. Scripts

The skill system has very little code. Three scripts back it.

| Script | Path | Trigger | Purpose |
|---|---|---|---|
| Skill trigger hint | `<agent-home>/scripts/skill-trigger-hint.sh` | Hook: `UserPromptSubmit` | Inject a system-priority reminder when execution-intent keywords appear AND a recent (<7d mtime) plan has unfinished `- [ ]`. Soft suggestion; never blocks. Only `/execute` gets a hook — `/plan` does not, by design (intent is undecidable). |
| Skill backup | `<agent-home>/scripts/skill-backup-all.sh` | Manual | Tarball-backup of the 11 user-managed skills incl. `plan` + `execute` before bulk frontmatter rewrites. |
| Skill lint | `<agent-home>/scripts/skill-lint.sh` | Manual / CI | Compatibility entrypoint for official-compatible Claude Code skill frontmatter lint. Canonical rules live in `skill-frontmatter.md`; `when_to_use` and other official fields are allowed. |
| Skill quality check | `<agent-home>/scripts/skill-quality-check.sh` | Manual / CI / framework-health | Validate owned skill frontmatter and hard-fail skill-layer rule-writing warnings. Standards-layer rule-lint remains advisory. |
| Skill zero-delete check | `<agent-home>/scripts/skill-zero-delete-check.sh` | Manual / CI | Asserts that progressive-disclosure splits (SKILL.md + `references/`) are content-preserving — every line in the original must still be greppable somewhere in the new layout. |

There is **no** backing script that "runs the plan" — `/execute` is the orchestration loop itself. The dispatch happens inside the assistant's tool calls (Bash, Agent, mcp__lmstudio__generate). The plan file (`.md`) is the only state.

---

## 5. Plan Files — Where the System's Output Lives

### 5.1 Path & ownership

| Plan owner | Path | Reason |
|---|---|---|
| Project-level (touches `~/Projects/X/`) | `~/Projects/X/.bdc/plans/` | Atomic commit = code (in that repo) + plan flip (same repo). |
| BDC (touches `${BDC_HOME:-$HOME/.bdc}/`) | `<agent-home>/plans/` | Same atomic property within `${BDC_HOME:-$HOME/.bdc}/`. |
| Shared / global (no single owner) | `<agent-home>/plans/` with `shared-` or `global-` prefix | No project repo owns it; BDC home is the catch-all. |

### 5.2 Filename + INDEX.md

- Convention: `{project}-{MMDD}-{topic}.md`, 2–4 word English slug.
- Example filenames: `shared-0425-watch-pr-decoupling.md`, `bdc-0426-skills-frontmatter.md`, `project-0427-launch-gates.md`.
- INDEX: `<agent-home>/plans/INDEX.md` carries one row per plan with status `active` / `done` / `abandoned` / `superseded`.
- Archive: `<agent-home>/plans/_archive/` for completed plans (kept out of git tracking — reference-only on disk).

### 5.3 Git-tracking decision (X2, 2026-04-26)

`<project>/.bdc/plans/*.md` is **git-tracked** by default; `_archive/` stays ignored. Rationale: `/execute` Step 7 commits code + plan flip atomically — if the plan isn't tracked, the audit trail is broken. `.gitignore` template lives in `plan-management.md § Path & Git Tracking`. `${BDC_HOME:-$HOME/.bdc}/` itself uses a deny-by-default whitelist (`!plans/`, `!plans/*.md`, `plans/_archive/`).

---

## 6. End-to-End Walkthrough

```
builder: 做计划，把 X 重构一下
                ↓
        /plan dispatched
        ┌─────────────────────────────────────┐
        │ 1. Positioning (one sentence)       │
        │ 2. Challenge premise                │
        │ 3. prior-art + knowledge-source prior art       │ ← parallel MCP calls
        │ 4. Pacing (Expansion/Hold/Reduction)│
        │ 5. Write to .bdc/plans/<f>.md    │ ← per plan-management.md format
        │    Append row to INDEX.md           │
        │ 6. feature-dev:code-architect opus  │ ← BLOCKING foreground review
        │    → verdict appended to plan       │
        └─────────────────────────────────────┘
                ↓
        Output: file path + reviewer verdict + 3 next-step options

builder: go (or 开始做 / 执行 / 跑起来)
                ↓
   skill-trigger-hint.sh fires (hook detects keyword + active plan)
                ↓
        /execute dispatched
        ┌─────────────────────────────────────┐
        │ TaskCreate one row per - [ ] step   │ ← TodoList primitive
        │ Per step:                           │
        │   • read action + verify + role     │
        │   • model-router.md → who runs it   │
        │   • dashboard (header + ▶ + Todo)   │
        │   • date +%s start                  │
        │   • dispatch (codex/Agent/lmstudio) │
        │   • run verify, capture output      │
        │   • date +%s end → duration         │
        │   • TaskUpdate subject + status     │
        │   • atomic commit (code + flip)     │
        │   • Edit - [ ] → - [x]              │
        └─────────────────────────────────────┘
                ↓
        All steps complete → INDEX.md status → done → mv to _archive/
```

---

## 7. Resource Map (absolute paths, in one place)

```
SKILL.md (the two skills)
  <agent-home>/skills/plan/SKILL.md
  <agent-home>/skills/execute/SKILL.md

Standards (rule sources)
  <agent-home>/standards/plan-management.md
  <agent-home>/standards/plan-playbook.md
  <agent-home>/standards/model-router.md
  <agent-home>/standards/dispatch.md
  <agent-home>/standards/debugging.md

Scripts (hook + maintenance)
  <agent-home>/scripts/skill-trigger-hint.sh         ← UserPromptSubmit hook
  <agent-home>/scripts/skill-backup-all.sh           ← manual backup
  <agent-home>/scripts/skill-lint.sh                 ← frontmatter compatibility wrapper
  <agent-home>/scripts/skill-quality-check.sh        ← skill quality hard check
  <agent-home>/scripts/skill-zero-delete-check.sh    ← rewrite safety

Plan files (system output)
  <agent-home>/plans/INDEX.md                        ← directory of plans
  <agent-home>/plans/<project>-<MMDD>-<topic>.md     ← active
  <agent-home>/plans/_archive/                       ← completed/abandoned

Design history (incident & decision logs)
  <agent-home>/plans/shared-0425-workflow-skills.md
  <agent-home>/plans/bdc-0426-skills-frontmatter.md
  <agent-home>/handoff/bdc-workflow-skills.md
  <agent-home>/handoff/skills-frontmatter.md

Hook registration (which hook calls which script)
  <agent-home>/settings.json   ← search for "skill-trigger-hint" / "UserPromptSubmit"

Global behavior rules (the meta-spec all of the above derives from)
  <home>/CLAUDE.md               § Planning Discipline / Writing Code / Debugging
  <agent-home>/CLAUDE.md       § Skills index
```

---

## 8. Common Failure Modes (recorded so they don't recur)

| Failure | Mechanism | Fix encoded as |
|---|---|---|
| Plan looks reviewed but reviewer was async | builder sees plan → says go → reviewer arrives 5 min later | `/plan` Step 6 is **blocking foreground** (decision 2026-04-26). |
| TodoList rows show `**bold**` literally | Markdown not rendered inside Claude Code TodoList rows | Subject template forbids markdown — plain text only (`/execute` Step 3a). |
| `/execute` claims success without running verify | "Codex said done, looks good" | Iron Law: re-run verify in the same message; 6 listed excuses all rejected. |
| `/execute` dispatched coding to `codex:codex-rescue`, got Spark output | rescue subagent leaves `--model` unset → falls back to config default Spark | Anti-pattern in `/execute` SKILL.md — coding tasks always direct heredoc, never via rescue. |
| Codex prompt with code blocks arrives empty / corrupted | zsh expanded backticks / `$VAR` / `\` inside double quotes | Single-quoted heredoc + `-` is mandatory; rule lives in `model-router.md § Prompt Passing`. |
| Header progress goes stale after status flip | TaskUpdate without paired chat header echo | Iron Law A — every TaskUpdate paired with `` `[N/M · X%]` `` echo in the same turn. |
| `/plan` hook fires on meta-discussion | Intent is not regex-detectable from prompt text alone | No hook layer for `/plan` — the LLM-side description is allowed (LLM has full context) but the context-blind hook is removed. Recorded in `skill-trigger-hint.sh` lines 10–15. |
| `_archive/` accumulates → trigger hook fires on stale plans | Old "ls plans/*.md" check always true | Hook adds mtime <7d filter + unfinished `- [ ]` grep. |

---

## 9. Open Boundary

This document is a snapshot. When SKILL.md or any standard changes, update only the affected section here — or better, treat this doc as derivable and regenerate it. The eight failure modes in § 8 are the load-bearing knowledge; the rest is navigation.
