# Changelog

## v5 — 2026-04-25

### Decoupled AI from PR-watch startup chain

PostToolUse hook now self-starts `pr-watch-loop` via `nohup + disown`.
Watch loop appends events to `${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl`. New
`UserPromptSubmit` hook (`pr-events-flush.sh`) injects unread events
into the AI's next prompt. AI is no longer in the startup chain.

You can now:
- Push or `gh pr create` from any Claude Code session — the watch
  starts automatically, no AI involvement required.
- Have the watch survive session end (`nohup + disown`).
- See PR status changes in the next prompt of any subsequent session,
  not just the session that started the watch.

### Tests

- 7 watch-loop unit tests (was 5; added 2 for events.jsonl emission)
- 10 hook-self-start assertions (new file: `test-auto-watch-on-push.sh`)
- 9 events-flush assertions (new file: `test-events-flush.sh`)
- 3 race tests: concurrent-push, fast-merge-race, cross-session
- Public BDC smoke covers the retained PR-watch fixtures.

## v4 — 2026-04-25

Initial PR-state-monitoring system. Branch protection in configured repos +
PostToolUse hint emit + AI manually starts watch via run_in_background.
Superseded by v5 after a fast-merge incident exposed why AI cannot be in the startup chain.
