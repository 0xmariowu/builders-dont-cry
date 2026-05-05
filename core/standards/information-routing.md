# Information Routing — "Where does this thing go?"

> One table + three-question decision tree + hard rules. When an AI session needs to decide where to write a note / plan / recommendation / insight, check here first.
>
> Last touched: 2026-04-18

## Hard Rules (two that cannot be broken)

**1. BDC runtime state never leaves the machine unless the builder explicitly exports it.** `${BDC_HOME:-$HOME/.bdc}/` is local agent state, not the public repository. Plans, handoffs, runtime events, caches, transcripts, usage logs, and private notes inside it must not be copied into GitHub, Slack, email, or any SaaS by an AI session.

**2. Secrets flow only through environment variables or the builder's chosen local secret store, never into tracked files.** Once an API key is committed to any git history, even a private repo, it is effectively unrecoverable. Reference by environment variable name only; never hardcode values.

## Four Sync Levels

Each piece of content is filed according to **"how many machines / how many people will see it"**:

| Level | Meaning | Typical examples |
|---|---|---|
| **L0 — local file only** | Builder's local machine only. No git at all | `${BDC_HOME:-$HOME/.bdc}/*`, local secret store |
| **L1 — local git, gitignored** | Inside a git repo directory but blocked by `.gitignore`. Not included on push | `HANDOFF.md`, `.bdc/plans/*.md`, `/experience/` (project-local) |
| **L2 — private remote** | Private repo — pushed but visible only to builder + authorized people | Private project tracked files |
| **L3 — public remote** | Public repo — visible to everyone | Public project tracked files; this BDC public repo |

**Upgrading a level is one-way and permanent**: once something reaches L3, treat it as permanently L3 (git history cannot be reliably erased).

## Lookup Table: Where Does This Go?

| Content type | Level | Specific path |
|---|---|---|
| Code / templates / CI / hooks | **Follows project visibility** (L2 or L3) | `{project}/src/...`, `configs/...`, etc. |
| README / CHANGELOG / CLAUDE.md / CONTRIBUTING | **Follows project visibility** | Project root |
| Session handoff (HANDOFF) | L0 | `${BDC_HOME:-$HOME/.bdc}/handoff/<topic-slug>.md` |
| Work plan (thinking-through-how-to-do-it) | L1 | `.bdc/plans/{date}-{topic}.md` (project-local) |
| Temporary project notes | L1 | `.claude/notes/` or appended to `HANDOFF.md` |
| Private cross-repo notes | **L0** | `${BDC_HOME:-$HOME/.bdc}/notes/shared/{date}-{topic}.md` |
| Project-level private notes (**only** when context is truly project-local) | L1 or L2 (**forbidden for public projects** — move to L0) | `{project}/.bdc/notes/{date}-{topic}.md` or another gitignored project-local path |
| AI-recommended repos / tools | **L0** | `${BDC_HOME:-$HOME/.bdc}/recs/master.md` |
| Shared architecture design / methodology | **L0** | `${BDC_HOME:-$HOME/.bdc}/notes/design/{date}-{topic}.md` |
| Host behavior rules | L0 | Host projection files such as `CLAUDE.md`, `AGENTS.md`, or Cursor rules |
| BDC config (hooks, standards, settings) | L0 | `${BDC_HOME:-$HOME/.bdc}/` |
| API keys / secrets | L0 (no git) | Builder's local secret store |
| Publicly promoted tool recommendations | L3 (case-by-case) | Public project docs |

## Three-Question Decision Tree (use when unsure)

**Before creating a new file or writing new content, answer these three questions:**

1. **Does this content contain project names, client names, competitive judgments, or personal/internal opinions?**
   - Yes → **L0 or L1**, never L2 or above. BDC is the default destination.
   - No → go to question 2.

2. **Does an AI session on another project need to know this content?**
   - Yes → **L0 (`${BDC_HOME:-$HOME/.bdc}/notes/shared/` or `${BDC_HOME:-$HOME/.bdc}/notes/design/`)**
   - Only this one project uses it → go to question 3.

3. **Do other contributors on this project (or your future self) need to see it?**
   - Yes → **follows project visibility** (L2 or L3 — project tracked files)
   - Only this session uses it → **L1** (project-local gitignored: `HANDOFF.md` or `.bdc/plans/`)

**When in doubt, default to L0 (BDC).** Upgrading a level is one-way; downgrading (scrubbing content from a public repo) is painful.

## Scope Note

**This document is a BDC internal process** — it tells an AI agent where to file notes, plans, and insights during session work. It is **not a development standard for any project**. Each project's own "what ships vs. what doesn't" boundary is governed by that project's release contract.

## Related Documents

- Host rules: `CLAUDE.md`, `AGENTS.md`, or Cursor rules
- Public repo rules: `${BDC_HOME:-$HOME/.bdc}/standards/public-repo.md`
- BDC operations manual: `${BDC_HOME:-$HOME/.bdc}/CLAUDE.md` when installed locally
