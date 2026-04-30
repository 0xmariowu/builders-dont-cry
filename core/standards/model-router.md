# Model Router

> Single source of truth for "which model for which task + how to invoke it".
> When upgrading models, edit only this file. CLAUDE.md / dispatch.md / skill / plan all reference this document.

---

## Role → Model Mapping

| Role | Current model | How to invoke | Use case |
|---|---|---|---|
| `orchestration` | Opus 4.7 (`xhigh`) | Current Claude Code session | Orchestrate / build / test / commit / minor typos / plan adjustments |
| `review` | Opus 4.7 (`xhigh`) | Current session or spawn `feature-dev:code-architect` model: opus | Final code / plan review |
| `coding` | **Codex GPT-5.5** (`xhigh`) | `codex exec -m gpt-5.5 -c model_reasoning_effort=xhigh` | New features / refactor / bug fix / test code / CI workflow |
| `chore` | **Codex GPT-5.3-codex-spark** (`xhigh` by default) | `codex exec` (Spark, inherits `effort=xhigh` from `<codex-home>/config.toml`) | Version bump / cleanup / migration / wait for CI |
| `docs` | **Codex GPT-5.3-codex-spark** (`xhigh` by default) | `codex exec` (Spark, inherits `effort=xhigh` from `<codex-home>/config.toml`) | CHANGELOG / README / spec md / SKILL.md edits |
| `research` | Sonnet 4.6 or Codex Spark | Agent tool `model: "sonnet"` or `codex exec` | Research / large-file reading / competitive analysis |
| `batch` | Qwen local (`qwen3-coder-next-mlx`) | `mcp__lmstudio__generate` (json_schema) | Concurrency ≥ 10 / batch scoring / labeling / translation |

### Machine-Readable Role Index

`plan-lint.sh` reads this block for family-level checks. Keep role names aligned with the 7-role enum.

```yaml
roles:
  orchestration: { model: opus-4.7, family: anthropic }
  review:        { model: opus-4.7, family: anthropic }
  coding:        { model: gpt-5.5, family: openai-codex }
  chore:         { model: gpt-5.3-codex-spark, family: openai-codex }
  docs:          { model: gpt-5.3-codex-spark, family: openai-codex }
  research:      { model: sonnet-4.6, family: anthropic }
  batch:         { model: qwen3-coder-next, family: qwen-local }
```

Cross-model review rule: for plan-driven work, `coding`, `chore`, and `docs` writer families should differ from the `review` family. Same-family Opus vs Sonnet is not cross-model review.

**Effort note**: `chore` / `docs` show `xhigh` because the global `<codex-home>/config.toml` sets `model_reasoning_effort = xhigh` and bare `codex exec` inherits it. To downshift on a trivial chore, pass `-c model_reasoning_effort=high` explicitly per invocation. Effort is a per-invocation override, not a per-role default — the table column is "what actually runs by default", not "what's hard-coded for this role".

**The 7 roles are empirically grounded**: 30-day commit-verb distribution showed fix 22 / chore 19 / docs 14 / feat 8. Roles map to those classes plus `orchestration` / `review` / `research` / `batch` for cross-cutting work.

**Plans specify role only, never model version**. Upgrade models by editing this table; plans stay unchanged.

### Display Contract

When orchestration dispatches a step, the chat-side line shown to builder is:

```
▶ `<step id> <step description>` · `<Model>/<Role>` · 业务: <plain Chinese description>
```

- `<Model>` MUST include version/tier (`Codex GPT-5.5`, `Codex Spark xhigh`, `Opus 4.7 xhigh`, `Qwen3-Coder-Next local`). Bare `Codex` / `Claude` / `Opus` is rejected.
- `<Role>` is the plan's `— <role>` tag (one of the 7 above).
- The 业务 description is plain Chinese — what's about to happen in product language. Do not use technical bracket tags like `[coding / GPT-5.5 / xhigh]` here. Because: builder doesn't read effort levels, model IDs, or routing tags.
- TodoList subjects (rendered separately by `/execute`) follow the longer template defined in `${BDC_HOME:-$HOME/.bdc}/skills/execute/SKILL.md`; they additionally carry `<duration>` and `<result>` fields. The `▶` chat line above is for the dispatch announcement, not the TodoList row.
- `completed` rows are historical fact: when fallback / escalation changes the model that actually ran, update the displayed Model accordingly — never claim a model that didn't execute the step.

### Anti-pattern: don't route `coding` through `codex:codex-rescue`

The `codex:codex-rescue` subagent is a thin forwarder. Its spec leaves `--model` unset → codex falls back to the config default (Spark) → silently downgrades any task tagged `coding` (which should run on GPT-5.5). Always dispatch `coding` via direct Bash heredoc form below. Use `codex:codex-rescue` only when builder explicitly asks for it (e.g. "用 rescue 看看").

---

## Codex Three Channels (context cost comparison — estimated from first principles, not measured)

| Channel | Command | Context cost | Speed | When to use |
|---|---|---|---|---|
| **`codex exec` (Bash) ⭐ default** | heredoc form, see § Prompt Passing below | **Low** — Claude only sees Bash stdout (a few bytes: "success" / error message). Codex writes files directly; main session context stays small. | Fast | **All coding / chore / docs tasks go here by default** |
| `mcp__codex__codex` (MCP) | `mcp__codex__codex(prompt=..., cwd=..., sandbox="workspace-write")` | **High** — request schema + Codex's returned code / logs / file diff all enter the main session context. 10 KB diff = 10 KB into context. | Medium | Short interactions / need structured JSON return / Codex needs to read the current Claude session context |
| `codex` interactive TUI | builder runs in terminal manually | N/A (not a Claude invocation) | Medium | builder manual use |

**Rationale** (from `codex --help` + e2b standard §7 experience):
- Bash tool results return only stdout (default 256K limit), after the command completes. Codex writes files inside the sandbox; stdout may be just one line "done".
- MCP tool results inject Codex's full JSON response (thinking + diff + file contents) into the main session's tool result message.
- No token-by-token measurement has been done; if there are doubts after a week, add a measurement pass then.

**`codex exec` flags (gotchas captured during 2026-04-25 E2E test)**:
- `--skip-git-repo-check` — required when cwd is outside a git repository (e.g. `/tmp/scratch/`). Without it, codex refuses with "Not inside a trusted directory". Add this flag whenever dispatching to a scratch/throwaway directory.
- `-C, --cd <DIR>` — tells codex to use the specified directory as its working root. Equivalent to `cd <DIR> && codex exec ...` and preferable when you don't want to mutate the parent shell's cwd.

---

## Prompt Passing — Heredoc Required

When passing prompts to `codex exec`, use **single-quoted heredoc + `-` positional arg**. Do not use `"<prompt>"` (double-quoted positional arg). Because: zsh expands backticks, variables, and backslashes before Codex receives the prompt.

```bash
codex exec -m gpt-5.5 -c model_reasoning_effort=xhigh - <<'CODEX_EOF'
<prompt — backticks, $vars, and \ are all safe inside>
CODEX_EOF
```

Why: zsh expands backticks (command substitution), `$VAR` / `$(…)` (variable / command substitution), and `\X` (escapes) inside double quotes. Plan steps and Codex Prompt Templates routinely contain markdown code blocks (`` `pytest -x` ``), file paths with `$VAR`, and YAML schemas — those tokens get **executed by zsh on the host before codex starts**. Symptoms: 0-byte output, hung Bash call (when the substituted command itself hangs), or codex receiving a prompt with backtick contents silently replaced by host-command output (or empty when the substituted command failed). Single-quoted `'CODEX_EOF'` disables every form of expansion; `-` tells codex to read the prompt from stdin (per `codex exec --help`: "If not provided as an argument or if `-` is used, instructions are read from stdin").

This rule has no exceptions. Even short prompts that "look safe today" rot the moment someone copies a code block into them.

---

## Default Parameters (builder's `<codex-home>/config.toml`)

```toml
model = "gpt-5.3-codex-spark"
model_reasoning_effort = "xhigh"
service_tier = "fast"
approval_policy = "never"
sandbox_mode = "danger-full-access"
```

**Meaning**:
- Without `-m`, `codex exec` uses Spark
- effort defaults to **xhigh** (builder's preference; medium / high not used because quality gap is significant)
- fast tier (OpenAI's fast lane for personal subscription)
- Sandbox approval disabled (builder has trusted all project paths)

---

## Per-Invocation Overrides

```bash
# Upgrade model (default Spark → 5.5). Effort already xhigh by default.
codex exec -m gpt-5.5 - <<'CODEX_EOF'
implement auth middleware
CODEX_EOF

# Explicit effort (redundant with config default, but safe to include — survives config drift)
codex exec -m gpt-5.5 -c model_reasoning_effort=xhigh - <<'CODEX_EOF'
<prompt>
CODEX_EOF

# Downgrade effort if you want a fast/light pass on a trivial chore
codex exec -c model_reasoning_effort=high - <<'CODEX_EOF'
quick rename
CODEX_EOF
```

**MCP channel override**:
```python
mcp__codex__codex(
  prompt="...",
  cwd="/path",
  sandbox="workspace-write",
  approval-policy="never",
  model="gpt-5.5",  # overrides default Spark
)
```

**Claude Code itself**: defaults to Opus 4.7 + `effort = xhigh`. To change, edit `${BDC_HOME:-$HOME/.bdc}/settings.json`, not this file.

---

## Fallback Policy

| Primary path fails | Fallback |
|---|---|
| **Codex 5.5 quota / 429** | Drop to Spark automatically (separate quota; builder's config defaults to Spark). Retry `codex exec` without `-m`. |
| **Codex any channel fails same task 2× in a row** | Escalate to Opus (Claude current session takes over). Do not keep retrying. |
| **Qwen local — out of memory / model not loaded** | Switch to Codex Spark (handles chore / batch tasks). |
| **MCP channel schema error** | Switch to `codex exec` Bash (flatter arguments, less error-prone). |

**Trigger logic**: when Codex fails, first check stderr for 429 (quota exceeded) — if yes, switch to Spark. Other errors (compile failure / test failure) → follow CLAUDE.md § Debugging to find root cause; do not fallback.

---

## Placeholders (future expansion)

| Role | Candidate | Status |
|---|---|---|
| `coding-fallback` | OpenRouter → DeepSeek / Claude Sonnet | placeholder |
| `research-private` | Qwen local / Llama 3.3 local | connected (lmstudio MCP) |
| `cheap-batch` | OpenRouter Haiku / Qwen Flash | placeholder |
| `eval` | Haiku 4.5 (`claude -p --model claude-haiku-4-5-20251001`) | connected (used for skill trigger eval) |

---

## Upgrade History

- **2026-04-25**: Initial version. Dropped Codex 5.4; Spark as default + 5.5 on-demand upgrade for the `coding` role (features / bug fix / refactor / test code / CI). The `review` role stays on Opus 4.7 — not Codex. Codex routing content from CLAUDE.md / dispatch.md moved here; those files retain pointers.
- **2026-04-26**: Mandated single-quoted heredoc + `-` for all `codex exec` invocations. Old `"<prompt>"` double-quoted positional form deprecated — zsh expanded backticks / `$vars` / `\` inside the quotes, corrupting prompts (especially YAML schemas and verify commands) and causing 0-byte hangs when a substituted command blocked. See § Prompt Passing.
- **2026-04-27**: Display contract (`▶` chat line + Model with version/tier rule) and `codex:codex-rescue` anti-pattern moved up from `execute` SKILL.md and dispatch.md so this file is the single source of truth. `chore` / `docs` effort column corrected from `high` to `xhigh by default` (the global config inherited by bare `codex exec`).
