#!/usr/bin/env bash
# pr-ci-fix-trigger.sh — PR CI 失败自动修复 agent 触发器
#
# pr-watch-loop.sh 检测到 "CI 有 FAILURE 且不是人类 CHANGES_REQUESTED" 时调用本
# 脚本. 跟 pr-resolve-trigger.sh 是兄弟脚本: 拉 PR meta + 失败 check 列表 + diff,
# 编 prompt 让 codex 自己 `gh run view --log-failed` 看日志, 定位+修代码+push.
#
# 共用 PR-级别 lockfile (/tmp/pr-agent-<slug>-<pr>.lock), 跟 resolve trigger 互
# 斥 — 同一 PR 任意时刻只允许一个 codex 在跑.
#
# Public BDC safety: live mutation is opt-in. The default is dry-run prompt
# generation only; set CIFIX_DRY_RUN=0 explicitly to allow clone/codex/push.
#
# Usage: bash pr-ci-fix-trigger.sh <repo> <pr-number>
#
# Env:
#   CIFIX_DRY_RUN            1=只写 prompt 不调 codex (default 1)
#   CIFIX_MAX_ATTEMPTS       单 PR 最大处理次数 (default 5)
#   CIFIX_LOG_DIR            日志目录 (default ${BDC_HOME:-$HOME/.bdc}/pr-resolve-logs)
#   CIFIX_SENSITIVE_PATHS    敏感路径 regex (PR diff 命中即转人工)
#   PR_EVENTS_FILE           事件 jsonl (default ${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl)

set -uo pipefail
unset GITHUB_TOKEN || true

REPO="${1:?usage: pr-ci-fix-trigger.sh <repo> <pr-number>}"
PR="${2:?usage: pr-ci-fix-trigger.sh <repo> <pr-number>}"

DRY_RUN="${CIFIX_DRY_RUN:-1}"
MAX_ATTEMPTS="${CIFIX_MAX_ATTEMPTS:-5}"
PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"
CIFIX_LOG_DIR="${CIFIX_LOG_DIR:-${BDC_HOME:-$HOME/.bdc}/pr-resolve-logs}"
mkdir -p "$CIFIX_LOG_DIR" "$(dirname "$PR_EVENTS_FILE")" 2>/dev/null || true

read -r -a SENSITIVE_PATTERNS <<< "${CIFIX_SENSITIVE_PATHS:-^\.github/workflows/ auth secret migration \.env}"
# Security-scan workflows: failures here mean either real leaks or signature
# tuning — both need human eyes. codex 不该自动 patch 这些 check.
read -r -a SENSITIVE_WORKFLOWS <<< "${CIFIX_SENSITIVE_WORKFLOWS:-gitleaks trivy semgrep codeql snyk dependabot codacy sonarqube}"

OWNER="${REPO%%/*}"
REPO_NAME="${REPO##*/}"
SLUG="${REPO//\//-}"

LOCKFILE="/tmp/pr-agent-${SLUG}-${PR}.lock"  # shared with pr-resolve-trigger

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

acquire_lock() {
  if [ -f "$LOCKFILE" ]; then
    local owner_pid
    owner_pid=$(cat "$LOCKFILE" 2>/dev/null)
    if [ -n "$owner_pid" ] && kill -0 "$owner_pid" 2>/dev/null; then
      emit_event "auto_ci_fix_skip_locked" "另一个 agent (pid $owner_pid) 正在跑此 PR"
      exit 0
    fi
    rm -f "$LOCKFILE"
  fi
  echo "$$" > "$LOCKFILE"
}

count_prior_attempts() {
  local n=0
  if [ -f "$PR_EVENTS_FILE" ]; then
    n=$(grep -c "\"repo\":\"$REPO\".*\"pr\":$PR.*\"type\":\"auto_ci_fix_spawned\"" \
          "$PR_EVENTS_FILE" 2>/dev/null) || n=0
  fi
  echo "${n:-0}"
}

regex_join() { local IFS='|'; echo "$*"; }

# ---------- gates ----------

acquire_lock

PRIOR=$(count_prior_attempts)
ATTEMPT=$((PRIOR + 1))

if [ "$PRIOR" -ge "$MAX_ATTEMPTS" ]; then
  emit_event "auto_ci_fix_skip_max_attempts" "已尝试 $PRIOR 次, 上限 $MAX_ATTEMPTS, 转人工"
  exit 0
fi

pr_meta=$(gh pr view "$PR" --repo "$REPO" \
  --json number,headRefName,headRefOid,baseRefName,reviewDecision,mergeStateStatus,statusCheckRollup,url,state,files 2>/dev/null)
if [ -z "$pr_meta" ]; then
  emit_event "auto_ci_fix_fail_fetch_meta" "gh pr view 失败"
  exit 1
fi

state=$(echo "$pr_meta" | jq -r '.state')
if [ "$state" != "OPEN" ]; then
  emit_event "auto_ci_fix_skip_not_open" "PR state=$state, 不处理"
  exit 0
fi

review_decision=$(echo "$pr_meta" | jq -r '.reviewDecision // ""')
if [ "$review_decision" = "CHANGES_REQUESTED" ]; then
  emit_event "auto_ci_fix_skip_human_changes_requested" "人类 reviewer 要求修改, 不动手"
  exit 0
fi

# Re-confirm CI failures still present (state may have flipped while watch sat
# in cooldown / queue). Pull only failing checks with their detailsUrl.
failing_json=$(echo "$pr_meta" | jq '[.statusCheckRollup[]? | select(.conclusion == "FAILURE") | {name, detailsUrl, workflowName}]')
fail_count=$(echo "$failing_json" | jq 'length')

if [ "$fail_count" -eq 0 ]; then
  emit_event "auto_ci_fix_skip_ci_green" "CI 已转绿, 不需要修"
  exit 0
fi

# Sensitive workflow guard: any failing check whose workflow name matches the
# security-scan blacklist (gitleaks / trivy / semgrep / codeql / snyk / ...) is
# flagged. Failures there mean either real leaks or signature tuning — both
# need human review, codex must not auto-patch.
sens_wf_pat=$(regex_join "${SENSITIVE_WORKFLOWS[@]}")
sensitive_wf_hits=$(echo "$failing_json" | jq -r --arg pat "$sens_wf_pat" \
  '[.[] | select((.workflowName // "") | test($pat; "i")) | "\(.name) (\(.workflowName))"] | unique | join(", ")')
if [ -n "$sensitive_wf_hits" ]; then
  emit_event "auto_ci_fix_skip_sensitive_workflow" "失败 check 属于安全扫描, 转人工: $sensitive_wf_hits"
  exit 0
fi

# Sensitive path guard: scan PR-changed files. If any modified file matches the
# sensitive blacklist, bail to human review — codex shouldn't touch CI/auth/etc.
sens_pat=$(regex_join "${SENSITIVE_PATTERNS[@]}")
sensitive_changed=$(echo "$pr_meta" | jq -r --arg pat "$sens_pat" \
  '[.files[]? | select(.path != null and (.path | test($pat; "i"))) | .path] | unique | join(", ")')
if [ -n "$sensitive_changed" ]; then
  emit_event "auto_ci_fix_skip_sensitive" "PR 修改了敏感路径, 转人工: $sensitive_changed"
  exit 0
fi

# ---------- build prompt ----------

head_ref=$(echo "$pr_meta" | jq -r '.headRefName')
head_sha=$(echo "$pr_meta" | jq -r '.headRefOid')
base_ref=$(echo "$pr_meta" | jq -r '.baseRefName')
pr_url=$(echo "$pr_meta" | jq -r '.url')

prompt_file="$CIFIX_LOG_DIR/${SLUG}-${PR}-cifix-attempt${ATTEMPT}-prompt.md"
log_file="$CIFIX_LOG_DIR/${SLUG}-${PR}-cifix-attempt${ATTEMPT}.log"

failing_blocks=$(echo "$failing_json" | jq -r '
  to_entries[]
  | "### [\(.key + 1)] `\(.value.name)` — workflow: `\(.value.workflowName // "?")`\n  Run URL: \(.value.detailsUrl)"
')

cat > "$prompt_file" <<PROMPT_EOF
# 自动 PR CI 修复任务

你是一个 headless agent, 任务是修 ${REPO}#${PR} 的 CI 失败让它转绿.

## PR 基本信息

- Repo: \`${REPO}\`
- PR #${PR} ($pr_url)
- Head: \`${head_ref}\` @ ${head_sha:0:7}
- Base: \`${base_ref}\`
- 本次是第 ${ATTEMPT}/${MAX_ATTEMPTS} 次自动尝试

## 失败的 CI checks (${fail_count} 个)

${failing_blocks}

## 你要做的

1. **看日志找根因**: 对每个失败 check, 跑

   \`\`\`bash
   # detailsUrl 末尾是 /actions/runs/<run-id>/job/<job-id>
   # 提取 job-id 后:
   gh run view --repo ${REPO} --log-failed --job <job-id>
   \`\`\`

   只看 failed step 的输出, 通常错误在末尾几十行. 多个 check 失败时分别看.

2. **改代码修问题**:
   - 改的文件不能命中敏感路径黑名单 (\`.github/workflows/\` / auth / secret / migration / \`.env\`)
   - 如果根因在 CI workflow yml / migration / auth, 不修, 输出说明转人工
   - 改完跑本地能跑的最小验证 (lint / typecheck / 改的文件相关的 unit test)

3. **commit + push**:
   - 单次只一个 commit, message 头一行说明修了什么 ("fix(ci): ...")
   - message 末尾加: \`Auto-fixed by pr-ci-fix-trigger (attempt ${ATTEMPT})\`
   - \`git push origin ${head_ref}\`

## 必须遵守

- 不要 close PR / 改 base branch / 改 PR description
- 不要修敏感路径文件 (上面已说)
- 推上去后 GitHub 会自动重跑 CI, 不要手动 trigger workflow
- 如果失败原因明显是 flaky (网络超时 / 第三方服务 5xx) 而不是代码问题, 不要 push commit, 直接输出说明: "flaky, 建议 rerun"

## 工作目录

cwd 已经是 ${REPO} 在 \`${head_ref}\` 上的 worktree, 干净状态. \`gh\` 已认证.

## 完成输出

最后输出 markdown 总结:
- 每个失败 check 的根因 (一句话)
- 改了哪些文件 + commit hash
- 哪些 check 不修 (列出原因, 比如 "属于敏感路径" / "flaky")
PROMPT_EOF

# ---------- DRY RUN ----------

if [ "$DRY_RUN" = "1" ]; then
  emit_event "auto_ci_fix_dry_run" "attempt ${ATTEMPT}, ${fail_count} failing checks, prompt=$prompt_file"
  echo "📝 [dry-run] prompt: $prompt_file"
  echo "📝 [dry-run] failing checks: ${fail_count}"
  echo "📝 [dry-run] 切 live: CIFIX_DRY_RUN=0 重跑"
  exit 0
fi

# ---------- LIVE ----------

worktree_dir="/tmp/pr-cifix-${SLUG}-${PR}-attempt${ATTEMPT}"
rm -rf "$worktree_dir"

emit_event "auto_ci_fix_spawned" "attempt ${ATTEMPT}, ${fail_count} failing checks, dir=$worktree_dir"

{
  echo "=== pr-ci-fix-trigger ${REPO}#${PR} attempt ${ATTEMPT} ==="
  echo "=== $(date -u +%Y-%m-%dT%H:%M:%SZ) ==="
  echo "=== prompt: $prompt_file ==="
} >> "$log_file"

if ! gh repo clone "$REPO" "$worktree_dir" -- --branch "$head_ref" --depth 30 >> "$log_file" 2>&1; then
  emit_event "auto_ci_fix_fail_clone" "clone $head_ref 失败, 看 $log_file"
  exit 1
fi

cd "$worktree_dir" || {
  emit_event "auto_ci_fix_fail_cd" "cd $worktree_dir 失败"
  exit 1
}

codex_status=0
codex exec --full-auto -C "$worktree_dir" - >> "$log_file" 2>&1 < "$prompt_file" || codex_status=$?

if [ "$codex_status" -ne 0 ]; then
  emit_event "auto_ci_fix_fail_codex" "codex 退出 $codex_status, 看 $log_file"
  exit 1
fi

emit_event "auto_ci_fix_completed" "attempt ${ATTEMPT} 完成, 看 $log_file"
exit 0
