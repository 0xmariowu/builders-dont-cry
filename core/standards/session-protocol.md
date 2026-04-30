# Session Protocol

This standard holds detailed session behavior that should not live fully in the always-on `CLAUDE.md` kernel.

## Session start

Confirm the target project before non-trivial work.

Look for context in this order:

1. Current project docs and plans.
2. Active handoff via `/pickup` when the user asks to resume.
3. Recent BDC experience notes when the task depends on prior findings.
4. `${BDC_HOME:-$HOME/.bdc}/standards/dispatch.md` when routing is unclear.

Do not auto-load large handoff files just because they exist. Instead, use `/pickup` only when the user asks to continue prior work. Because: unsolicited context loading pollutes the main window.

## Handoff

Use `/handoff` when a session with code, config, BDC, or planning changes is ending.

The handoff should record:

- what changed
- evidence gathered
- decisions and why
- unresolved risks
- exact next step

Cross-project and BDC handoffs live under `${BDC_HOME:-$HOME/.bdc}/handoff/`. Experience notes live under `${BDC_HOME:-$HOME/.bdc}/experience/` or the project experience directory.

## Evidence

After running tests, health checks, lint, or smoke scripts, capture the result while it is fresh.

Record:

- command run
- pass/fail
- important count line or failure line
- artifact path when useful

Do not report completion from memory. Instead, cite the command output or artifact. Because: evidence decays quickly across long sessions.

## Review Protocol

When dispatching a reviewer, use fix-first handling:

- auto-fix mechanical issues when clearly safe
- ask on logic or design changes
- batch ask items into one response

Review severity order:

1. P0: security, data integrity, race conditions, enum completeness, destructive behavior
2. P1: behavioral bug, missing verification, scope drift
3. P2: clarity, style, maintainability

## PR Watch

PR watch state lives in `${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl`.

Do not infer auto-watch progress only from live GitHub numbers. Instead, inspect the event log when reporting whether watch has already spawned agents. Because: live GitHub state does not show background automation history.

## Private Memory Handling

Private memory, mantra, or personal note systems are outside public BDC core.

Do not recall, paraphrase, or publish private memory content from model memory. If a project has an explicit local private-memory integration, follow that project's private rules and keep the content out of public artifacts.
