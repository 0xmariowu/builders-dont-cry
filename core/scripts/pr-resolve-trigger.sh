#!/usr/bin/env bash
# pr-resolve-trigger.sh — PR 自动 resolve agent 触发器
#
# pr-watch-loop.sh 检测到 "CI 全绿 + 有 unresolved bot review threads + 不是
# CHANGES_REQUESTED" 时调用本脚本。本脚本拉 PR 元数据 + threads 全文 + diff,
# 编 prompt, 在 /tmp worktree 里启 codex exec 让它处理 (改代码 + push, 或
# reply + resolve). 全程异步, watch loop 不阻塞.
#
# Public BDC safety: live mutation is opt-in. The default is dry-run prompt
# generation only; set RESOLVE_DRY_RUN=0 explicitly to allow clone/codex/push.
#
# Usage: bash pr-resolve-trigger.sh <repo> <pr-number>
#
# Env:
#   RESOLVE_DRY_RUN          1=只写 prompt 不调 codex (default 1, safe public default)
#   RESOLVE_MAX_ATTEMPTS     单 PR 最大处理次数 (default 5)
#   RESOLVE_LOG_DIR          日志目录 (default ${BDC_HOME:-$HOME/.bdc}/pr-resolve-logs)
#   PR_EVENTS_FILE           事件 jsonl (default ${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl)
#   RESOLVE_BOT_AUTHORS      bot 作者白名单, 空格分隔 regex
#                            (default "copilot-pull-request-reviewer coderabbitai")
#   RESOLVE_SENSITIVE_PATHS  敏感路径 regex, 空格分隔
#                            (default "^\.github/workflows/ auth secret migration \.env")

set -uo pipefail
unset GITHUB_TOKEN || true

REPO="${1:?usage: pr-resolve-trigger.sh <repo> <pr-number>}"
PR="${2:?usage: pr-resolve-trigger.sh <repo> <pr-number>}"

DRY_RUN="${RESOLVE_DRY_RUN:-1}"
MAX_ATTEMPTS="${RESOLVE_MAX_ATTEMPTS:-5}"
PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"
RESOLVE_LOG_DIR="${RESOLVE_LOG_DIR:-${BDC_HOME:-$HOME/.bdc}/pr-resolve-logs}"
mkdir -p "$RESOLVE_LOG_DIR" "$(dirname "$PR_EVENTS_FILE")" 2>/dev/null || true

# Defaults: bot 白名单 + 敏感路径黑名单
read -r -a BOT_AUTHORS <<< "${RESOLVE_BOT_AUTHORS:-copilot-pull-request-reviewer coderabbitai}"
read -r -a SENSITIVE_PATTERNS <<< "${RESOLVE_SENSITIVE_PATHS:-^\.github/workflows/ auth secret migration \.env}"

OWNER="${REPO%%/*}"
REPO_NAME="${REPO##*/}"
SLUG="${REPO//\//-}"

LOCKFILE="/tmp/pr-agent-${SLUG}-${PR}.lock"  # PR-level mutex shared with pr-ci-fix-trigger
ATTEMPT=0  # set later after counting prior attempts

cleanup_own_lockfile() {
  [ -f "$LOCKFILE" ] && [ "$(cat "$LOCKFILE" 2>/dev/null)" = "$$" ] && \
    rm -f "$LOCKFILE" 2>/dev/null
  return 0
}
trap 'cleanup_own_lockfile' EXIT
trap 'cleanup_own_lockfile; exit 130' INT
trap 'cleanup_own_lockfile; exit 143' TERM

# ---------- helpers ----------

emit_event() {
  local event_type="$1" payload="$2"
  local ts line
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  line=$(jq -nc --arg ts "$ts" --arg repo "$REPO" --argjson pr "$PR" \
    --arg type "$event_type" --arg payload "$payload" \
    '{ts:$ts, repo:$repo, pr:$pr, type:$type, payload:$payload}')
  echo "$line" >> "$PR_EVENTS_FILE"
}

# Concurrency guard: refuse to run if another instance for this PR is alive.
acquire_lock() {
  if [ -f "$LOCKFILE" ]; then
    local owner_pid
    owner_pid=$(cat "$LOCKFILE" 2>/dev/null)
    if [ -n "$owner_pid" ] && kill -0 "$owner_pid" 2>/dev/null; then
      emit_event "auto_resolve_skip_locked" "另一个 trigger (pid $owner_pid) 正在跑"
      exit 0
    fi
    rm -f "$LOCKFILE"
  fi
  echo "$$" > "$LOCKFILE"
}

count_prior_attempts() {
  local n=0
  if [ -f "$PR_EVENTS_FILE" ]; then
    # grep -c exits 1 when 0 matches (still outputs 0); swallow non-zero exit.
    n=$(grep -c "\"repo\":\"$REPO\".*\"pr\":$PR.*\"type\":\"auto_resolve_spawned\"" \
          "$PR_EVENTS_FILE" 2>/dev/null) || n=0
  fi
  echo "${n:-0}"
}

regex_join() {
  # Join args with | for grep -E / jq test()
  local IFS='|'
  echo "$*"
}

# ---------- gates ----------

acquire_lock

PRIOR=$(count_prior_attempts)
ATTEMPT=$((PRIOR + 1))

if [ "$PRIOR" -ge "$MAX_ATTEMPTS" ]; then
  emit_event "auto_resolve_skip_max_attempts" "已尝试 $PRIOR 次, 上限 $MAX_ATTEMPTS, 转人工"
  exit 0
fi

# Re-fetch PR meta inside the trigger (caller may have stale fingerprint)
pr_meta=$(gh pr view "$PR" --repo "$REPO" \
  --json number,headRefName,headRefOid,baseRefName,reviewDecision,mergeStateStatus,statusCheckRollup,url,state 2>/dev/null)
if [ -z "$pr_meta" ]; then
  emit_event "auto_resolve_fail_fetch_meta" "gh pr view 失败"
  exit 1
fi

state=$(echo "$pr_meta" | jq -r '.state')
if [ "$state" != "OPEN" ]; then
  emit_event "auto_resolve_skip_not_open" "PR state=$state, 不处理"
  exit 0
fi

review_decision=$(echo "$pr_meta" | jq -r '.reviewDecision // ""')
if [ "$review_decision" = "CHANGES_REQUESTED" ]; then
  emit_event "auto_resolve_skip_human_changes_requested" "人类 reviewer 要求修改, 不动手"
  exit 0
fi

ci_failures=$(echo "$pr_meta" | jq '[.statusCheckRollup[]? | select(.conclusion == "FAILURE")] | length')
if [ "$ci_failures" -gt 0 ]; then
  emit_event "auto_resolve_skip_ci_failed" "$ci_failures 个 check 红, 等 CI 修好"
  exit 0
fi

# Pull all unresolved threads with full content
threads_json=$(gh api graphql -f query='
query($owner: String!, $repo: String!, $pr: Int!) {
  repository(owner: $owner, name: $repo) {
    pullRequest(number: $pr) {
      reviewThreads(first: 100) {
        nodes {
          id
          isResolved
          isOutdated
          path
          line
          comments(first: 20) {
            nodes {
              author { login }
              body
            }
          }
        }
      }
    }
  }
}' -F owner="$OWNER" -F repo="$REPO_NAME" -F pr="$PR" 2>/dev/null)

if [ -z "$threads_json" ]; then
  emit_event "auto_resolve_fail_fetch_threads" "GraphQL reviewThreads 拉取失败"
  exit 1
fi

unresolved=$(echo "$threads_json" | jq '[.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved == false)]')
unresolved_count=$(echo "$unresolved" | jq 'length')

if [ "$unresolved_count" -eq 0 ]; then
  emit_event "auto_resolve_skip_no_threads" "无 unresolved threads, 可能已自然 merge"
  exit 0
fi

# Filter to bot-authored threads only
bot_pat=$(regex_join "${BOT_AUTHORS[@]}")
bot_threads=$(echo "$unresolved" | jq --arg pat "$bot_pat" \
  '[.[] | select(.comments.nodes[0].author.login | test($pat; "i"))]')
bot_count=$(echo "$bot_threads" | jq 'length')

if [ "$bot_count" -eq 0 ]; then
  non_bot_authors=$(echo "$unresolved" | jq -r '[.[] | .comments.nodes[0].author.login] | unique | join(", ")')
  emit_event "auto_resolve_skip_no_bot_threads" "$unresolved_count 条 thread 全是非 bot ($non_bot_authors), 转人工"
  exit 0
fi

# Sensitive path check — any bot thread on sensitive path => bail
sens_pat=$(regex_join "${SENSITIVE_PATTERNS[@]}")
sensitive_hits=$(echo "$bot_threads" | jq -r --arg pat "$sens_pat" \
  '[.[] | select(.path != null and (.path | test($pat; "i"))) | .path] | unique | join(", ")')
if [ -n "$sensitive_hits" ]; then
  emit_event "auto_resolve_skip_sensitive" "命中敏感路径, 转人工: $sensitive_hits"
  exit 0
fi

# ---------- build prompt ----------

head_ref=$(echo "$pr_meta" | jq -r '.headRefName')
head_sha=$(echo "$pr_meta" | jq -r '.headRefOid')
base_ref=$(echo "$pr_meta" | jq -r '.baseRefName')
pr_url=$(echo "$pr_meta" | jq -r '.url')

prompt_file="$RESOLVE_LOG_DIR/${SLUG}-${PR}-attempt${ATTEMPT}-prompt.md"
log_file="$RESOLVE_LOG_DIR/${SLUG}-${PR}-attempt${ATTEMPT}.log"

# Render thread blocks (jq -r 输出 markdown)
thread_blocks=$(echo "$bot_threads" | jq -r '
  to_entries[]
  | "### [\(.key + 1)] `\(.value.path):\(.value.line // "?")` — @\(.value.comments.nodes[0].author.login)\n\nThread ID: `\(.value.id)`\n\n" +
    (.value.comments.nodes | map("> **@\(.author.login)**: \(.body)") | join("\n\n"))
')

cat > "$prompt_file" <<PROMPT_EOF
# 自动 PR review 处理任务

你是一个 headless agent, 任务是处理 ${REPO}#${PR} 的 review threads, 让 PR 进入 mergeable 状态.

## PR 基本信息

- Repo: \`${REPO}\`
- PR #${PR} ($pr_url)
- Head: \`${head_ref}\` @ ${head_sha:0:7}
- Base: \`${base_ref}\`
- 本次是第 ${ATTEMPT}/${MAX_ATTEMPTS} 次自动尝试

## 待处理的 review threads (${bot_count} 条 bot review, 全 unresolved)

${thread_blocks}

## 你要做的

按顺序处理每条 thread, 每条都必须有结论 (改 / 不改+解释), 不能跳过.

### 决策规则

- **建议合理 + 实际可改** → 改文件 + commit + push + resolve
- **建议合理但范围超出本 PR** → reply 解释 "本 PR 不改, 另开 issue/PR" + resolve
- **建议不适用 / 已经做了 / 误报** → reply 解释为什么不接受 + resolve
- **建议涉及 \`.github/workflows/\` / auth / secrets / migrations / .env** → 不改, reply "需要人工确认" + **不要 resolve**, 留给builder看

### 必须遵守

- 单次处理只允许 1 个 commit (把所有 thread 修改集中到一个 commit, message 列出修了哪些 thread)
- commit message 末尾加: \`Auto-resolved by pr-resolve-trigger (attempt ${ATTEMPT})\`
- push 用 \`git push origin ${head_ref}\` (head ref 是 \`${head_ref}\`)
- 所有 GraphQL 调用用 \`gh api graphql\` (已 \`unset GITHUB_TOKEN\`, 用builder PAT)

### resolve thread

\`\`\`bash
gh api graphql -f query='
mutation(\$id: ID!) {
  resolveReviewThread(input: {threadId: \$id}) {
    thread { id isResolved }
  }
}' -F id="<thread-id>"
\`\`\`

### reply thread (要先 reply 再 resolve)

\`\`\`bash
gh api graphql -f query='
mutation(\$id: ID!, \$body: String!) {
  addPullRequestReviewThreadReply(input: {pullRequestReviewThreadId: \$id, body: \$body}) {
    comment { id }
  }
}' -F id="<thread-id>" -F body="<reply text>"
\`\`\`

## 工作目录

cwd 已经是 ${REPO} 在 \`${head_ref}\` 上的 worktree, 干净状态. \`gh\` 已认证.

## 完成输出

最后输出一段 markdown 总结:
- 改了哪些文件 + commit hash
- 每条 thread 的处置: \`[1] resolved (改了)\` / \`[2] resolved (reply 解释不改)\` / \`[3] left for human\`

如果遇到无法处理的情况 (比如所有 thread 都涉及敏感路径), 不 push 不 commit, 直接输出说明.
PROMPT_EOF

# ---------- DRY RUN ----------

if [ "$DRY_RUN" = "1" ]; then
  emit_event "auto_resolve_dry_run" "attempt ${ATTEMPT}, ${bot_count} threads, prompt=$prompt_file"
  echo "📝 [dry-run] prompt: $prompt_file"
  echo "📝 [dry-run] threads: ${bot_count} (bot)"
  echo "📝 [dry-run] 切 live 模式: RESOLVE_DRY_RUN=0 重跑同命令"
  exit 0
fi

# ---------- LIVE: clone + spawn codex ----------

worktree_dir="/tmp/pr-resolve-${SLUG}-${PR}-attempt${ATTEMPT}"
rm -rf "$worktree_dir"

emit_event "auto_resolve_spawned" "attempt ${ATTEMPT}, ${bot_count} threads, dir=$worktree_dir"

{
  echo "=== pr-resolve-trigger ${REPO}#${PR} attempt ${ATTEMPT} ==="
  echo "=== $(date -u +%Y-%m-%dT%H:%M:%SZ) ==="
  echo "=== prompt: $prompt_file ==="
} >> "$log_file"

if ! gh repo clone "$REPO" "$worktree_dir" -- --branch "$head_ref" --depth 30 >> "$log_file" 2>&1; then
  emit_event "auto_resolve_fail_clone" "clone $head_ref 失败, 看 $log_file"
  exit 1
fi

cd "$worktree_dir" || {
  emit_event "auto_resolve_fail_cd" "cd $worktree_dir 失败"
  exit 1
}

# Codex exec — full-auto, danger-full-access (builder的 default config)
# Pass prompt 通过 stdin 避免命令行长度限制
codex_status=0
codex exec --full-auto -C "$worktree_dir" - >> "$log_file" 2>&1 < "$prompt_file" || codex_status=$?

if [ "$codex_status" -ne 0 ]; then
  emit_event "auto_resolve_fail_codex" "codex 退出 $codex_status, 看 $log_file"
  exit 1
fi

emit_event "auto_resolve_completed" "attempt ${ATTEMPT} 完成, 看 $log_file"
exit 0
