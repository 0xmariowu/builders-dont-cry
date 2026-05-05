# pr-watch automation

> PR watch automation system。AI 不参与启动链路 — hook 自启 daemon，状态变化通过 `pr-events.jsonl` 跨 session 推回 AI。完整文档见 `docs/pr-watch/docs-OVERVIEW.md`。

## v7 主架构（当前）

```
git push / gh pr create
       ↓ PostToolUse hook (auto-watch-on-push.sh)
pr-watch-register.sh           writes state-dir/active/<slug>-<pr>.meta
       ↓
pr-watch-ensure-daemon.sh      single instance via /tmp/bdc-pr-watch-daemon.lock
       ↓
pr-watch-daemon.sh             one process polls every PR every 30s
       ↓ append
${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl
       ↓ UserPromptSubmit hook (pr-events-flush.sh)
AI sees `📊 PR watch · N active` dashboard with [action_tag] per row
```

- Legacy `pr-watch-loop.sh` (per-PR fan-out) is kept as a fallback when `pr-watch-register.sh` is missing.
- `pr-webhook-server.py` is an **optional accelerator** — collapses 30s polling latency to seconds when fed dirty markers, but the daemon stays the source of truth (GitHub does not auto-retry failed deliveries).

## 架构（v5，历史）

```
┌─────────────────────────────────────────────────────────────────┐
│  AI session A (push / gh pr create)                             │
│       │                                                          │
│       ▼ Bash tool                                                │
│  PostToolUse hook (auto-watch-on-push.sh)                        │
│       │ check lockfile                                           │
│       │ nohup + disown                                           │
│       ▼                                                          │
│  pr-watch-loop.sh (background)         /tmp/watch-pr-X-N.lock    │
│       │ poll gh pr view every 30s                                │
│       │ detect baseline / state_change / merged / post-merge CI  │
│       ▼                                                          │
│  ${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl  (append; O_APPEND atomic)            │
│       │                                                          │
│       │ [session A may end here. nohup keeps loop alive.]        │
│       │                                                          │
│  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ │
│                                                                   │
│  AI session B (next prompt — same or different session)          │
│       │                                                          │
│       ▼ user prompt                                              │
│  UserPromptSubmit hook (pr-events-flush.sh)                      │
│       │ mkdir lock                                               │
│       │ tail -c +cursor → jq format                              │
│       │ stdout (max 10 lines) → injected into AI context         │
│       │ update cursor to EOF                                     │
│       ▼                                                          │
│  AI sees "📢 PR watch updates: ..." and reacts                   │
└─────────────────────────────────────────────────────────────────┘
```

**Why v5**: v4 emitted hint text expecting AI to manually start watch via `Bash run_in_background:true`. A fast-merge incident (2026-04-25) proved this fragile — the PR merged in seconds, the session ended soon after, and watch never ran. v5 removes AI from the startup chain entirely.

## 文件清单

```
scripts/
├── pr-watch-loop.sh           # 后台 polling: gh pr view + GraphQL reviewThreads
│                              # 状态变化 echo stdout + append events.jsonl
├── auto-watch-on-push.sh      # PostToolUse hook (Bash tool):
│                              # 检测 git push / gh pr create → nohup 启 watch
│                              # lockfile 防重复进程
├── pr-events-flush.sh         # UserPromptSubmit hook:
│                              # 读 events.jsonl unread 部分 → 格式化 stdout
│                              # cursor 跟踪 byte offset · mkdir lock 防并发
├── session-start-watching.sh  # SessionStart hook (legacy v4 path):
│                              # 读 HANDOFF.md `Watching:` 行 → emit hint
│                              # （SessionStart 没有 push 事件可 hook，保留依赖 AI）
└── setup-branch-protection.sh # 历史脚本，已 deprecated 安全阻断；当前以 public fixtures 验证 GitHub 现状

tests/fixtures/watch-pr/
├── daemon-mock.sh
├── daemon-supervision.sh
├── auto-register.sh
├── auto-detect.sh
├── events-flush.sh
├── backfill.sh
├── post-merge.sh
├── auto-remediation.sh
├── ignore-lifecycle.sh
├── webhook-server.py
└── webhook-setup.sh
```

## 持久化文件

| 文件 | 内容 | 生命周期 |
|---|---|---|
| `${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl` | watch loop 写入的 event JSON lines | 持续累积，watch 退出后保留 |
| `${BDC_HOME:-$HOME/.bdc}/pr-events.cursor` | 已读 byte offset | flush 后更新到 EOF |
| `/tmp/watch-pr-<repo>-<pr>.lock` | watch 进程 PID（由 hook 或 watch 本身写入） | watch 退出时自动清理（仅当 PID 匹配自己） |
| `/tmp/pr-events-flush.lock` | flush 进程互斥目录 | flush 退出时 rmdir |

## Event schema

```json
{
  "ts":      "2026-04-25T12:34:56Z",
  "repo":    "example/search-app",
  "pr":      395,
  "type":    "baseline | state_change | merged | closed | post_merge_pass | post_merge_fail | post_merge_timeout | post_merge_skip",
  "payload": "human-readable summary"
}
```

## 跑测试

```bash
bash tests/smoke.sh
bash tests/fixtures/watch-pr/daemon-supervision.sh
python3 tests/fixtures/watch-pr/webhook-server.py
```

## v4 → v5 主要变化

| 维度 | v4 | v5 |
|---|---|---|
| Hook 输出 | hint 文本给 AI 看 | 静默 (push 链路) |
| Watch 启动 | AI 主动 `Bash run_in_background:true` | hook `nohup + disown` |
| 状态推送 | watch stdout → background process → AI session | events.jsonl → UserPromptSubmit flush → AI |
| Session 结束 | watch 死 | watch 活 (nohup) |
| 跨 session | 不支持 | events.jsonl 持久化，下次 prompt 自动 flush |
| AI 参与 | prompt-following 必须成功 | 完全不参与启动 |
| 重复启动 | 没防 | lockfile + pid 检查 |

## 延伸

- **design notes**: see `docs/pr-watch/docs-OVERVIEW.md`.
- **branch protection**: `scripts/setup-branch-protection.sh` is deprecated in public BDC; use dry-run output and repository-admin review before applying branch protection changes.
