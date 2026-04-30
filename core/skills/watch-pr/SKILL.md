---
name: watch-pr
description: Manage the v7 PR-watch daemon for the user — start/stop watching specific PRs, list current dashboard, force-resume an ignored PR. The PostToolUse hook auto-registers any PR after `git push` / `gh pr create`, so this skill is for on-demand operations, not for starting the auto chain. Use when the builder says /watch-pr / 盯一下 #N / 看 PR 进度 / 监控 PR / 停掉 PR / unignore PR / 别盯了, or you need to operate on a PR the user did not push from this session.
---

# /watch-pr — operate the PR watch daemon

The architecture has a single long-running `bdc watch-pr daemon` polling
every active PR. The PostToolUse hook auto-registers PRs after push, so
the day-to-day flow needs zero AI involvement. This skill exposes the
**manual control surface** for cases the hook does not cover.

## v7 automatic chain (you do not participate)

```
git push / gh pr create
       ↓
PostToolUse hook (auto-watch-on-push.sh)
  → bdc pr-auto-register --repo <owner/name> --pr <n>
       ↓
.bdc/state/pr-watch/active/<slug>-<pr>.json written
daemon supervision starts or keeps the daemon alive
       ↓
daemon polls every 30s (gh pr view + GraphQL reviewThreads)
  state change → emit baseline / state_change / merged / etc.
       → .bdc/events/pr-events.jsonl
       ↓
[next user prompt, any session]
       ↓
UserPromptSubmit hook (pr-events-flush.sh)
  → renders 📊 dashboard with [action_tag] per row
  → AI sees the dashboard at the top of the next prompt
```

## Manual operations (the skill's job)

### `/watch-pr <N>` — start watching PR #N in the current repo

```bash
unset GITHUB_TOKEN
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
bdc watch-pr register "$repo" <N> --reason "manual /watch-pr"
```

`bdc watch-pr register` writes the active record. The daemon will pick
the PR up on its next tick.
Idempotent — safe to call when the PR is already being watched.

### `/watch-pr <repo> <N>` — start watching a PR in any repo

```bash
bdc watch-pr register <owner>/<repo> 187 --reason "manual /watch-pr"
```

### `/watch-pr stop <N>` (or `<repo> <N>`) — permanently stop watching this PR

```bash
unset GITHUB_TOKEN
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
bdc watch-pr ignore "$repo" <N>
```

Writes `state-dir/ignored/<slug>-<pr>.json`, cleans every stale state
file (active meta / fingerprint / post-merge / cooldown / last_change /
per-PR lock), emits a `watch_ignored` event. The daemon will not
re-discover this PR until you run unignore. Use this when the user
says "别盯了 / 停掉 / 转人工 / 这个 PR 我自己来".

### `/watch-pr unignore <N>` (or `<repo> <N>`) — resume watching after stop

```bash
unset GITHUB_TOKEN
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
bdc watch-pr unignore "$repo" <N>
```

Removes the ignored marker, emits `watch_unignored`, force-registers
the PR so the daemon picks it up immediately on the next tick.
Symmetric to stop. Idempotent — silent no-op if the PR was not ignored.

### `/watch-pr` — list all open PRs in the current repo (no state change)

```bash
unset GITHUB_TOKEN
gh pr list --state open --json number,title,headRefName,reviewDecision,mergeable,statusCheckRollup \
  | jq -r '.[] | "PR #\(.number) [\(.headRefName)] \(.title)\n  reviewDecision: \(.reviewDecision // "none") | mergeable: \(.mergeable)"'
```

### `/watch-pr all` — overview across all 4 active repos

```bash
unset GITHUB_TOKEN
for repo in <owner>/<repo> <owner>/<repo> <owner>/<repo> <owner>/<repo>; do
  echo "=== $repo ==="
  gh pr list --repo "$repo" --state open --json number,title,reviewDecision,mergeable \
    | jq -r '.[] | "  #\(.number) \(.title) [review:\(.reviewDecision // "n/a") merge:\(.mergeable)]"' || echo "  (no open PRs)"
done
```

## Daemon lifecycle (reference, not for routine use)

| Operation | Command |
|-----------|---------|
| Run one polling loop | `bdc watch-pr daemon --once` |
| Start service wrapper | `bdc pr-watch-service start` |
| Check service wrapper | `bdc pr-watch-service status` |
| Stop service wrapper | `bdc pr-watch-service stop` |

The service wrapper owns daemon process state. If the host cannot keep a
service alive, run `bdc watch-pr daemon --once` from a prompt or CI job
and report the degraded mode.

## v7 event files

| File | Purpose |
|------|---------|
| `.bdc/events/pr-events.jsonl` | Append-only event log (baseline / state_change / merged / watch_ignored / watch_unignored / etc.) |
| `.bdc/state/pr-watch/events.cursor` | flush-hook read offset |
| `.bdc/state/pr-watch/active/<slug>-<pr>.json` | Registered PRs |
| `.bdc/state/pr-watch/ignored/<slug>-<pr>.json` | User-stopped PRs (persistent across daemon restarts) |
| `.bdc/state/pr-watch/daemon.pid` | Daemon single-instance lock |

To view all historical events for a PR:

```bash
cat .bdc/events/pr-events.jsonl | jq 'select(.repo == "<owner>/<repo>" and .pr == 187)'
```

## Fallback

If the daemon cannot run on a host, use `bdc watch-pr status` and
`bdc pr-events-flush` as CLI fallback. Report the degraded state rather
than pretending the PR is being watched.
