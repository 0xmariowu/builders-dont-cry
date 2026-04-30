# /execute Progress Dashboard — full template + worked example

> Reference for `${BDC_HOME:-$HOME/.bdc}/skills/execute/SKILL.md § Per-Step Loop Step 3`. The main SKILL.md keeps a ≤10-line summary and points here for the full template.

The progress dashboard has three required parts every step:

- (a) **TodoList block** — Claude Code native primitive, rendered via `TaskCreate` / `TaskUpdate`
- (b) **chat header line** — printed in chat above the TodoList
- (c) **chat dispatch line** — printed in chat below the TodoList (the `▶` line)

The mechanism was empirically verified by screenshot test (2026-04-26). builder is a monitor, not a developer; this dashboard tracks progress + outcome, not code internals.

## a) TodoList block — TaskCreate / TaskUpdate (Claude native)

At `/execute` start, **immediately** TaskCreate one task per plan `- [ ]` step, in plan order. Format the `subject` field as **plain text only** — markdown is NOT rendered inside TodoList rows; literal `**`, backticks, `_`, etc. show as raw characters and look ugly. Subject template:

```
<step id> <step description> — <Model>/<Role> · <duration> · <result> [⚠ <exception>]
```

- `<step id>` = `S1` for flat plans; `F002 S3` for layered F+S plans.
- `<Model>` = the **actual model that ran (or will run)** the step, **including version/tier**. Acceptable examples: `Codex GPT-5.5`, `Codex Spark`, `Opus 4.7 xhigh`, `Sonnet 4.6`, `Qwen3-Coder-Next local`. Forbidden: bare `Codex` / `Claude` / `Opus` / `Sonnet` without version/tier.
- `<Role>` = plan's trailing `— <role>` tag (Coding / Chore / Docs / Orchestration / Review / Research / Batch).
- `<duration>`: completed → elapsed time (`2m18s`); in_progress → `开始`; pending → omit.
  - **How to compute**: AI has no built-in stopwatch. At dispatch start, run `date +%s` via Bash and remember the value (echo it in chat: `▶ S3 起点 t=1745678901`). After verify finishes, run `date +%s` again, subtract, format as `XmYs` (e.g. `138s` → `2m18s`), and TaskUpdate the subject. No `date` calls = no duration field allowed; never fabricate.
- `<result>`: completed → `通过` or `失败`; in_progress / pending → omit.
- `⚠ <exception>` (only on non-default path; happy path stays silent):
  - `⚠ 降级 from <planned model> (<reason>)` — fallback (e.g. 429)
  - `⚠ 重试 <N> 次` — Codex was retried before passing
  - `⚠ 升级 <model>` — escalated after consecutive failures

At each step boundary, TaskUpdate to flip status: `pending` → `in_progress` (when about to dispatch) → `completed` (when verify passes). The Claude Code client auto-renders the visual differentiation:

- completed: `✓` + entire row strikethrough
- in_progress: `■` + entire row bold (UI auto, not from markdown)
- pending: `□` + plain

When fallback / escalation changes the actual model, **TaskUpdate the subject** to reflect the model that actually ran — `completed` rows are historical fact, never claim a model that didn't execute that step.

Default model-per-role mapping comes from `${BDC_HOME:-$HOME/.bdc}/standards/model-router.md` (coding → `Codex GPT-5.5`, chore/docs → `Codex Spark`, orchestration → `Opus 4.7`, batch → `Qwen local`, research → `Sonnet 4.6`, review → `Opus 4.7`).

## b) chat header line — printed in chat above the TodoList

```
`[N/M · X%]` · 当前 `<step id> <step description>`
```

Wrap `[N/M · X%]` and the current step in **backticks** so the chat-side markdown renderer treats them as inline code → blue highlight. Inline code rendering is verified to work in chat main flow (it does NOT work inside TodoList rows).

## c) chat dispatch line — printed in chat below the TodoList

```
▶ `<step id> <step description>` · `<Model>/<Role>` · 业务: <plain-language description>
```

Wrap step + Model/Role in backticks (blue highlight). Business description is plain Chinese — describe what's about to happen (e.g. `集成测试覆盖登录 + 鉴权`). Do not use technical tags like `[coding / GPT-5.5 / xhigh]` here. Because: builder reads business progress in this line, not effort levels, model IDs, or routing tags.

## Worked example

What builder sees after S2 fell back, S3 retried, S4 about to dispatch:

chat (header, above TodoList):
```
`[3/5 · 60%]` · 当前 `S4 integration test`
```

TodoList block (auto-rendered by Claude Code):
```
✓ S1 加 AuthToken type — Codex GPT-5.5/Coding · 2m18s · 通过
✓ S2 wire middleware — Codex Spark/Coding · 5m04s · 通过 ⚠ 降级 from GPT-5.5 (429)
✓ S3 add JWT validator — Codex GPT-5.5/Coding · 4m22s · 通过 ⚠ 重试 1 次
■ S4 integration test — Codex GPT-5.5/Coding · 开始
□ S5 docs update — Codex Spark/Docs
```

chat (▶ dispatch line, below TodoList):
```
▶ `S4 integration test` · `Codex GPT-5.5/Coding` · 业务: 集成测试覆盖登录 + 鉴权
```
