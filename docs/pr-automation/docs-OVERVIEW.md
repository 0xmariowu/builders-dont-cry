# pr-automation — 完整概览

> 项目根目录: `<projects-root>/pr-automation/`
> 当前架构: **v7 (单进程 daemon) + webhook hybrid accelerator (可选)**
> 触发 / 数据流核心: hook 自启 daemon · jsonl 持久化 · prompt 注入

---

## 1. 这个项目解决什么问题

### 痛点
Claude Code 在写代码、push、开 PR 之后，AI 本身**不会**主动盯 PR 后续状态（CI 跑完没？reviewer 提了什么？merge 了吗？merge 后 main CI 又出事没？）。结果就是：
- AI push 完就当没事了，PR 出问题没人管
- 即使知道要盯，AI 启的后台轮询会随 session 结束而死
- 跨 session 看不到上一个 session 启的 watch 输出
- review bot（CodeRabbit / Copilot）留的可机器处理的意见，每次都要人手 resolve

### 目标
1. **零 AI 介入**: `git push` / `gh pr create` 之后自动有进程在盯，AI 不用做任何事
2. **跨 session 可见**: 任何 session 下次 prompt 时都能看到 PR 最新状态
3. **可自动行动**: CI 失败 / review bot 留 thread 时自动 spawn codex agent 去修，敏感场景（workflow 文件、secret、auth）转人工
4. **持久化**: 进程死了、笔记本睡了、session 结束都不丢状态
5. **架构清爽**: 一个 daemon 管所有 PR，不要 N 个 nohup 散在各处

### 范围（什么不做）
- 不做 GitHub 第三方集成（不发 Slack / 邮件）
- 不做"全公司多 repo 平台"（只服务builder自己 4 个 active repo）
- **不把 webhook 当唯一真相源** — webhook 只是加速器；polling daemon 仍是兜底，理由见 § 8

---

## 2. 完整文件清单（绝对路径）

### 2.1 项目本体（git 仓库）

```
<projects-root>/pr-automation/
├── README.md                                     # v5 旧介绍（保留作历史）
├── CHANGELOG.md
├── .gitignore
├── .git/
│
├── docs/
│   └── OVERVIEW.md                               # 本文档
│
├── scripts/                                      # 11 个脚本
│   │  ── v7 daemon 路径（主路径） ──
│   ├── watch-pr-daemon.sh                        # 单进程 daemon，一把扫所有 active PR
│   ├── watch-pr-register.sh                      # 写 active/<slug>-<pr>.meta + ensure daemon
│   ├── watch-pr-ensure-daemon.sh                 # 单实例锁 + nohup 启 daemon
│   ├── auto-watch-on-push.sh                     # PostToolUse hook → register（fallback 走 v5）
│   ├── session-start-backfill-watch.sh           # SessionStart hook → register 漏网 PR
│   │  ── webhook accelerator（可选） ──
│   ├── pr-webhook-server.py                      # HTTP 接收，HMAC + dedup + dirty marker
│   ├── setup-webhooks.sh                         # gh api 创建 4 repo webhook，--dry-run 默认
│   │  ── launchd 安装（可选） ──
│   ├── install-launchd.sh                        # 安装 daemon plist，--dry-run 默认
│   │  ── 自动 agent triggers（不变） ──
│   ├── pr-resolve-trigger.sh                     # review thread 自动 resolve
│   ├── pr-ci-fix-trigger.sh                      # CI 失败自动修复
│   │  ── legacy / deprecated ──
│   ├── watch-pr-loop.sh                          # v5 per-PR 进程，留作 fallback
│   ├── session-start-watching.sh                 # legacy v4，保留兼容
│   └── setup-branch-protection.sh                # deprecated；--apply 阻断，e2e F001 二件套接管验证
│
├── launchd/
│   └── com.builder.watch-pr-daemon.plist          # KeepAlive=true 的 launchd plist 模板
│
└── tests/                                        # 9 个测试 + fixtures
    ├── test-watch-loop.sh                        # legacy v5 watch loop（仍跑，14 cases）
    ├── test-watch-daemon.sh                      # v7 daemon（11 cases，含 dirty marker）
    ├── test-auto-watch-on-push.sh                # hook → register 路径 + fallback (10 cases)
    ├── test-events-flush.sh                      # v6 dashboard flush (10 cases)
    ├── test-cross-session.sh                     # daemon 跨 subshell 存活 (3)
    ├── test-fast-merge-race.sh                   # PR #395 快速 merge 复现 (5)
    ├── test-concurrent-push.sh                   # 3 hook → 1 meta + 1 daemon (3)
    ├── test-webhook-server.py                    # webhook server (17 cases)
    ├── e2e-full-flow.sh                          # v5 端到端
    ├── fixtures/webhook/                         # 4 个 GitHub event 样本
    │   ├── pull_request_synchronize.json
    │   ├── workflow_run_completed.json
    │   ├── issue_comment_on_issue.json
    │   └── issue_comment_on_pr.json
    └── e2b/
        ├── release.yaml
        └── mock-gh.sh
```

### 2.2 Symlinks 进 ${BDC_HOME:-$HOME/.bdc}/scripts/（Claude Code BDC 实际调用的路径）

```
<agent-home>/scripts/auto-watch-on-push.sh           → ../Projects/pr-automation/scripts/auto-watch-on-push.sh
<agent-home>/scripts/watch-pr-loop.sh                → ../Projects/pr-automation/scripts/watch-pr-loop.sh    (legacy fallback)
<agent-home>/scripts/watch-pr-daemon.sh              → ../Projects/pr-automation/scripts/watch-pr-daemon.sh  (v7 主)
<agent-home>/scripts/watch-pr-register.sh            → ../Projects/pr-automation/scripts/watch-pr-register.sh
<agent-home>/scripts/watch-pr-ensure-daemon.sh       → ../Projects/pr-automation/scripts/watch-pr-ensure-daemon.sh
<agent-home>/scripts/watch-pr-stop.sh                → ../Projects/pr-automation/scripts/watch-pr-stop.sh
<agent-home>/scripts/watch-pr-unignore.sh            → ../Projects/pr-automation/scripts/watch-pr-unignore.sh
<agent-home>/scripts/pr-events-flush.sh              → ../Projects/pr-automation/scripts/pr-events-flush.sh
<agent-home>/scripts/session-start-backfill-watch.sh → ../Projects/pr-automation/scripts/session-start-backfill-watch.sh
```

### 2.3 Skill 入口

```
<agent-home>/skills/watch-pr/SKILL.md     # builder /watch-pr 命令的入口（仍是 v5 文案，待更新）
```

### 2.4 运行时数据 / 状态文件

| 路径 | 内容 | 生命周期 |
|------|------|----------|
| `${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl` | watch loop / daemon 写入的 event JSON 行 | 持续累积 |
| `${BDC_HOME:-$HOME/.bdc}/pr-events.cursor` | flush 已读 byte offset | UserPromptSubmit 后更新到 EOF |
| `${BDC_HOME:-$HOME/.bdc}/watch-pr-state/active/<slug>-<pr>.meta` | 注册的 PR meta（repo, pr, first_seen, reason）| daemon 在 PR terminal 后删 |
| `${BDC_HOME:-$HOME/.bdc}/watch-pr-state/fingerprints/<slug>-<pr>.fp` | 上一次 fingerprint 字符串 | 同上 |
| `${BDC_HOME:-$HOME/.bdc}/watch-pr-state/post_merge/<slug>-<pr>.json` | post-merge phase 的 merge_sha + start_ts | 通过 / 失败 / timeout 后删 |
| `${BDC_HOME:-$HOME/.bdc}/watch-pr-state/cooldown-<slug>-<pr>` | resolve / ci-fix trigger 上次 spawn 时间 | TTL 软过期 |
| `${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.jsonl` | webhook server 写入的 dirty marker | 持续累积 |
| `${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.cursor` | daemon 已消费 byte offset | 每个 tick 更新 |
| `${BDC_HOME:-$HOME/.bdc}/pr-webhook-deliveries.jsonl` | webhook delivery dedup（id + ts）| 截 10000 条 |
| `/tmp/pr-automation-daemon.lock` | daemon 单实例锁，pid | daemon 退出时清 |
| `/tmp/watch-pr-<slug>-<pr>.lock` | per-PR lock（pid = daemon pid）| daemon 在 finalize 时删；EXIT 不删（让下次 daemon 接管）|
| `/tmp/pr-events-flush.lock` | flush 互斥目录 | flush 退出时 rmdir |
| `/tmp/pr-agent-<slug>-<pr>.lock` | resolve / ci-fix trigger 互斥 | trigger 完成后清 |
| `/tmp/pr-agent-spawn-<slug>-<pr>.log` | trigger spawn stdout/stderr | 永久（手动清）|
| `${BDC_HOME:-$HOME/.bdc}/pr-resolve-logs/` | resolve / ci-fix trigger 详细日志 | 永久 |
| `~/Library/LaunchAgents/com.builder.watch-pr-daemon.plist` | launchd plist（仅当 install-launchd --apply 后存在）| 用 `install-launchd.sh --unload` 删 |
| `/tmp/watch-pr-daemon.log` | daemon stdout/stderr | 永久（手动清）|

### 2.5 Hook 配置（在 `<agent-home>/settings.json` 里的关联点）

```jsonc
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          { "type": "command", "command": "bash \"$HOOK_DIR/auto-watch-on-push.sh\"" }
        ]
      }
    ],
    "UserPromptSubmit": [
      // pr-events-flush.sh
    ],
    "SessionStart": [
      { "type": "command", "command": "bash \"$HOOK_DIR/session-start-watching.sh\"" },
      { "type": "command", "command": "bash \"$HOOK_DIR/session-start-backfill-watch.sh\"" }
    ]
  }
}
```

### 2.6 关联文档 / 历史记录

```
docs/pr-automation/README.md
docs/pr-automation/CHANGELOG.md
tests/fixtures/watch-pr/
```

---

## 3. 开发目的（按时间线讲）

### v4 (2026-04-25 早) — 起点
PostToolUse hook emit hint，AI 用 `Bash run_in_background:true` 启 watch loop。

### PR #395 事故 (2026-04-25)
PR 7 秒就 merge，session 4:58 结束，watch loop **从来没启动过**。AI 在启动链路里 = 不可靠。

### v5 (2026-04-25 晚) — 解耦
hook 自己 nohup + disown 起 watch，AI 不在启动链路里。`pr-events.jsonl` 持久化通道 + UserPromptSubmit flush hook。

### v5.1 (2026-04-26)
session-start-backfill 修补"外部 push 漏网"BUG 2。

### v5.2 (2026-04-26)
auto-resolve / ci-fix trigger，敏感路径转人工。

### v6 (2026-04-26 晚)
flush 输出从 changelog 改 dashboard + diff。

### **v7 (2026-04-27) — 单进程 daemon**
- 把 N 个 nohup watch-pr-loop.sh 收成一个 daemon
- daemon 一把扫所有 active PR（registered ∪ gh pr list 联合集，避免 open-then-merge 漏掉）
- 每个 PR 仍写 `/tmp/watch-pr-<slug>-<pr>.lock`，flush hook dashboard 渲染契约不变
- `watch-pr-loop.sh` 留作 fallback，register 脚本缺失时 hook 自动走旧路径
- 可选 launchd plist 让 daemon 笔记本醒来自动续命（默认不 load）

### **v7.1 (2026-04-27) — webhook hybrid accelerator**
- 加 `pr-webhook-server.py` —— HMAC SHA-256 校验、X-GitHub-Delivery 去重、事件最小白名单
- webhook 收到事件 → 写 dirty marker → daemon 下一 tick 立即 refresh 该 PR（不等 30s polling）
- **明确不替代 polling**：GitHub 不重投失败 delivery，Mac 睡眠 / 网断时丢的事件由 daemon 兜底捞回

---

## 4. 实现思路（按数据流讲）

### 4.1 启动链路（push → daemon 接管该 PR）

```
AI 跑 git push
       ↓
PostToolUse hook → auto-watch-on-push.sh
   ├─ grep 是不是 git push / gh pr create
   ├─ cd cwd → gh repo view 拿 owner/repo
   ├─ pr-create → grep stdout 里的 PR URL
   │   push     → gh pr list --head <branch>
   ├─ register 存在？是 → bash watch-pr-register.sh repo pr trigger
   │                       ↓ 写 active/<slug>-<pr>.meta + bash ensure-daemon
   │                       ↓ ensure-daemon 检查 /tmp/pr-automation-daemon.lock
   │                         pid 活 → exit 0
   │                         pid 死 → nohup bash watch-pr-daemon.sh & disown
   │   否 → fallback: nohup bash watch-pr-loop.sh repo pr （旧 v5 路径）
   └─ exit 0
```

### 4.2 daemon 主循环

```
while true:
  tick++
  ── 信号源 ──
  pairs = consume_dirty_markers()      # webhook 推过来的 PR (优先)
        ∪ discover_prs()                # registered ∪ gh pr list 4 repo
  ── 处理每个 (repo, pr) ──
  for pair in pairs:
    process_pr(repo, pr):
      写 /tmp/watch-pr-<slug>-<pr>.lock = $$
      若有 post_merge state → handle_post_merge() (gh run list)
      否则:
        gh pr view + gh api graphql (review threads) → fingerprint
        新增/变化 → emit_event baseline/state_change + maybe_trigger
        terminal MERGED → emit merged + 写 post_merge state
        terminal CLOSED → emit closed + finalize_pr
  sleep WATCH_INTERVAL=30
```

### 4.3 cross-session 推送链路（不变，flush hook 已兼容）

```
AI session B 输入下一个 prompt
       ↓
UserPromptSubmit hook → pr-events-flush.sh
   ├─ 扫 /tmp/watch-pr-*.lock → 收 live watcher（kill -0 验活 → daemon pid 活就行）
   ├─ 渲染 dashboard 行：📊 PR watch · N active
   ├─ 读 events.jsonl 自 cursor 起 → 渲染 ▸ since last prompt diff
   └─ 写 EOF 到 cursor
       ↓
   stdout 进 AI 下一个 prompt
```

### 4.4 webhook 加速链路（可选）

```
GitHub 推 webhook
       ↓
（HTTPS reverse proxy: Tailscale Funnel / cloudflared / nginx）
       ↓
pr-webhook-server.py (本地 9123)
   ├─ verify HMAC SHA-256（header X-Hub-Signature-256）
   ├─ event ∈ ACCEPTED_EVENTS 白名单？
   ├─ X-GitHub-Delivery 已 seen？是 → 204
   ├─ extract_pr → (repo, pr, reason)
   ├─ append dirty marker → ${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.jsonl
   ├─ subprocess.run(register repo pr "webhook:..." ) (timeout 2s)
   └─ 202 queued
       ↓
（≤ 30s 后）daemon 下一 tick consume_dirty_markers → 立即 refresh 该 PR
```

### 4.5 漏网兜底链路（不变）

```
SessionStart hook → session-start-backfill-watch.sh
   ├─ for each active repo: gh pr list --author @me --state open
   └─ 每个 PR → bash watch-pr-register.sh repo pr "session-start backfill"
       ↓
   emit backfill_watch_register event
```

### 4.6 自动 agent 链路（不变）

```
daemon process_pr → maybe_trigger
   ├─ CI 失败 → spawn pr-ci-fix-trigger.sh
   └─ CI 全绿 + BLOCKED/BEHIND + unresolved bot thread → spawn pr-resolve-trigger.sh
       (敏感路径 → emit auto_..._skip_sensitive_workflow，不 spawn)
```

---

## 5. Event schema（jsonl 内容定义）

`${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl` (daemon 写)：

```json
{
  "ts":      "2026-04-27T03:00:00Z",
  "repo":    "example/search-app",
  "pr":      395,
  "type":    "baseline | state_change | merged | closed |
              post_merge_pass | post_merge_fail | post_merge_timeout | post_merge_skip |
              stuck_reminder | watch_idle_exit |
              backfill_watch_register | watch_skip |
              auto_resolve_trigger | auto_resolve_spawned |
              auto_resolve_skip_sensitive | auto_resolve_completed |
              auto_ci_fix_spawned | auto_ci_fix_skip_sensitive_workflow",
  "payload": "human-readable summary"
}
```

`${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.jsonl` (webhook server 写)：

```json
{
  "ts": 1714186800,
  "delivery": "abc-123",
  "event": "pull_request",
  "action": "synchronize",
  "repo": "example/search-app",
  "pr": 42,
  "reason": "pr:synchronize"
}
```

---

## 6. 配置常量（环境变量覆盖）

| 变量 | 默认 | 用途 |
|------|------|------|
| `WATCH_INTERVAL` | 30 | daemon 每轮 polling 间隔（秒）|
| `POST_MERGE_MAX_MIN` | 20 | merge 后等 main CI 上限（分钟）|
| `MAX_CONSECUTIVE_ERRORS` | 10 | 连续 fetch 失败上限 → 退出 |
| `DAEMON_MAX_TICKS` | 0 (unbounded) | 测试用，到点 daemon 退出 |
| `PR_AUTOMATION_REPOS` | 4 active repos | daemon discover 范围 |
| `PR_AUTOMATION_GH_USER` | `github-user` | gh pr list --author |
| `PR_WATCH_DAEMON_LOCK` | `/tmp/pr-automation-daemon.lock` | daemon 单实例锁 |
| `PR_WATCH_STATE_DIR` | `${BDC_HOME:-$HOME/.bdc}/watch-pr-state` | meta / fp / post_merge |
| `PR_WATCH_LOCK_DIR` | `/tmp` | per-PR lock 目录 |
| `PR_WATCH_DIRTY_FILE` | `${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.jsonl` | webhook → daemon 通道 |
| `PR_WATCH_DIRTY_CURSOR` | `${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.cursor` | daemon 已消费 offset |
| `PR_EVENTS_FILE` | `${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl` | event 写入位置 |
| `PR_EVENTS_MAX` | 10 | flush diff 行数上限 |
| `RESOLVE_AUTO_TRIGGER` | 1 | 0=禁用 auto-spawn |
| `RESOLVE_COOLDOWN_SEC` | 300 | trigger spawn 间隔 |
| `RESOLVE_DRY_RUN` / `CIFIX_DRY_RUN` | 1 | 0=真跑 codex |
| `RESOLVE_BOT_AUTHORS` | `copilot-pull-request-reviewer coderabbitai` | 哪些作者算 bot |
| `RESOLVE_SENSITIVE_PATHS` | `^\.github/workflows/ auth secret migration \.env` | 命中转人工 |
| `PR_WEBHOOK_PATH` | `/github/webhook` | server 路径 |
| `PR_WEBHOOK_HOST` | `127.0.0.1` | server bind |
| `PR_WEBHOOK_PORT` | `9123` | server port |
| `PR_WEBHOOK_SECRET` | （**必填**） | HMAC 共享密钥 |
| `PR_WEBHOOK_URL` | （setup-webhooks **必填**） | 公网 HTTPS URL |
| `PR_WEBHOOK_SEEN_FILE` | `${BDC_HOME:-$HOME/.bdc}/pr-webhook-deliveries.jsonl` | dedup 记录 |
| `PR_WEBHOOK_SEEN_RETENTION` | 10000 | dedup 截断阈值 |

---

## 7. 测试矩阵（覆盖什么）

| 文件 | 数量 | 覆盖维度 |
|------|------|----------|
| `test-watch-loop.sh` | 14 | legacy v5 watch loop 行为 |
| `test-watch-daemon.sh` | 11 | v7 discovery / 多 PR 单 daemon / fingerprint 稳定 / merged finalize / ensure-daemon 幂等 / **dirty marker 立即 refresh** |
| `test-auto-watch-on-push.sh` | 10 | hook → register 路径 + register 缺失 fallback |
| `test-events-flush.sh` | 10 | v6 dashboard 渲染 + cursor + 并发 + lock 隔离 |
| `test-cross-session.sh` | 3 | daemon 跨 subshell 存活 + jsonl 跨 shell 读 |
| `test-fast-merge-race.sh` | 5 | PR #395 7s merge 复现 |
| `test-concurrent-push.sh` | 3 | 3 hook → 1 meta + 1 daemon |
| `test-webhook-server.py` | 17 | HMAC verify / dedup / event 白名单 / issue_comment PR 过滤 / ping / 错路径 |
| **合计** | **73** | 全绿 |
| `e2e-full-flow.sh` | 28 (24 PASS + 4 pre-existing branch-protection fail) | v5 端到端 |
| `e2b/release.yaml` | sandbox 矩阵 | linux_smoke + concurrency |

---

## 8. 已知限制 / 演进方向（已论证）

### v7 daemon 解决了什么
- N×nohup 收成 1×daemon → 进程管理简化
- launchd KeepAlive=true → 笔记本醒来自动续命（前提：跑过 install-launchd --apply）
- 一处状态目录 → 调试 / dump 都看一处
- post-merge 不再阻塞 daemon（state 文件代替 inner loop）

### v7 仍未解决
1. **延迟 ≤ 30s**（polling 间隔决定）—— webhook 加速可缩到秒级
2. **API 配额**：每 30s 1 GraphQL + N×REST，N PR 时仍线性 —— 后续可合并到 1 GraphQL 拉所有 PR

### webhook 路线为什么是 hybrid 不是替代

**GitHub 不会自动重投失败 delivery**。
- Mac 睡眠时网络挂 → delivery 401/connection-refused → GitHub 标记失败，不重投
- 接收 server 崩溃 / 暂停 → 同上
- 所以 webhook 永远只是"加速器"
- daemon 30s polling 是**最终一致性兜底**

参考文档：
- https://docs.github.com/en/webhooks/about-webhooks
- https://docs.github.com/en/webhooks/using-webhooks/best-practices-for-using-webhooks
- https://docs.github.com/en/webhooks/using-webhooks/handling-failed-webhook-deliveries
- https://docs.github.com/en/webhooks/using-webhooks/delivering-webhooks-to-private-systems

### `gh webhook forward` 为什么不能当生产链路
- 文档明确："designed for use during testing and development, not supported for production"
- 重连 3 次 5s 固定，无指数退避，无 ping/pong
- 同一 repo 同时只能一个人 forward
- WebSocket API 没有官方文档

---

## 9. 演进决策日志

| 日期 | 版本 | 决策 | 触发 |
|------|------|------|------|
| 2026-04-25 早 | v4 | hint emit + AI 自启 | 起点 |
| 2026-04-25 晚 | v5 | hook nohup 自启 + jsonl 持久化 | PR #395 7s merge race |
| 2026-04-26 | v5.1 | session-start-backfill | ExampleSearch #421/#419 漏网 |
| 2026-04-26 | v5.2 | auto-resolve / ci-fix trigger | review bot thread 太烦 |
| 2026-04-26 晚 | v6 | flush 改 dashboard + diff | v5 输出冗余 |
| **2026-04-27** | **v7** | **N nohup → 1 daemon** | 进程管理碎、未来扩展 |
| **2026-04-27** | **v7.1** | **webhook hybrid (server + dirty marker)** | 30s 延迟 + API 空转，加速器 |

---

## 10. 操作手册

### 日常

```bash
# 看当前所有活跃 watcher（dashboard 也会自动出现在每个 prompt）
ls /tmp/watch-pr-*.lock 2>/dev/null

# 看历史事件
cat ${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl | jq .

# 看 daemon 当前 active 注册
ls ${BDC_HOME:-$HOME/.bdc}/watch-pr-state/active/

# 跑全套测试
cd <builders-dont-cry-repo>
for t in tests/test-*.sh; do echo "== $t =="; bash "$t" 2>&1 | tail -2; done
python3 tests/test-webhook-server.py
```

### v7 daemon

```bash
# 手动启 daemon（一般不用，hook 自动启）
bash ${BDC_HOME:-$HOME/.bdc}/scripts/watch-pr-ensure-daemon.sh

# 看 daemon 是否在跑
cat /tmp/pr-automation-daemon.lock && ps -p $(cat /tmp/pr-automation-daemon.lock)

# 强制停 daemon
pid=$(cat /tmp/pr-automation-daemon.lock); [ -n "$pid" ] && kill "$pid"

# 还原老笔记本备份后：清掉旧版 daemon-lock（v6/v7 早期路径），避免双 daemon
rm -f /tmp/watch-pr-daemon.lock      # legacy v7 path, removed in S4

# 装 launchd（可选，让 daemon 笔记本重启 / 醒来自动续命）
bash ${BDC_HOME:-$HOME/.bdc}/scripts/install-launchd.sh --dry-run     # 看会做什么
bash ${BDC_HOME:-$HOME/.bdc}/scripts/install-launchd.sh --apply       # 真装
bash ${BDC_HOME:-$HOME/.bdc}/scripts/install-launchd.sh --unload      # 卸载
```

### v7.1 webhook（可选，需要公网 HTTPS endpoint）

```bash
# 1. 准备一个公网 HTTPS URL，例如 Tailscale Funnel / cloudflared
#    URL 形如: https://yourname.tail-scale.ts.net/github/webhook

# 2. 设置 secret（永远不要 echo / 写进 git）
export PR_WEBHOOK_SECRET="$(openssl rand -hex 32)"
# Persist it in your own password manager or host secret manager.
# Do not commit it and do not paste the value into chat.

# 3. 启 webhook server（前台）
PR_WEBHOOK_SECRET="$PR_WEBHOOK_SECRET" \
  python3 <builders-dont-cry-repo>/core/scripts/pr-webhook-server.py

# 4. 反代你的 server。Tailscale Funnel 例：
#    tailscale serve --bg --https=443 --set-path=/github/webhook http://localhost:9123/github/webhook

# 5. 配 4 个 repo 的 webhook
PR_WEBHOOK_URL="https://your.public.url/github/webhook" \
PR_WEBHOOK_SECRET="$PR_WEBHOOK_SECRET" \
  bash <builders-dont-cry-repo>/core/scripts/setup-webhooks.sh --dry-run
# 检查没问题再 --apply
```

### Trigger 控制

```bash
# 关掉 auto-trigger（临时）
export RESOLVE_AUTO_TRIGGER=0

# 切真跑 codex（默认 dry-run）
export RESOLVE_DRY_RUN=0 CIFIX_DRY_RUN=0
```
