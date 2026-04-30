#!/usr/bin/env bash
# watch-pr-loop.sh — 后台 watch 一个 PR 的全部状态
#
# Usage: bash ${BDC_HOME:-$HOME/.bdc}/scripts/watch-pr-loop.sh <repo> <pr-number>
#   <repo>: owner/repo (e.g. example/repo)
#   <pr-number>: PR number
#
# 设计目标:
#   AI 用 Bash run_in_background:true 启动这个脚本,
#   stdout 输出会被 Claude Code 当作 session notification 推给 AI.
#
# 行为:
#   每 INTERVAL 秒 polling PR 状态 (gh pr view + GraphQL reviewThreads)
#   第一轮成功 fetch 输出 "当前状态 baseline" 总览
#   之后状态变化时输出 "state changed" 提示 (fingerprint 比对)
#   PR merged 后进入 post-merge phase:
#     拿 mergeCommit.oid -> polling main 关联 workflow runs
#     最多 POST_MERGE_MAX_MIN * 2 轮 (每轮 30s = 1 分钟 2 轮)
#   PR closed 或 post-merge done 退出.
#
# Env vars:
#   WATCH_INTERVAL          每轮 sleep 秒数 (default 30, test 设小加速)
#   POST_MERGE_MAX_MIN      post-merge watch 上限 (default 20 min)
#   MAX_CONSECUTIVE_ERRORS  连续 fetch 失败后进入 backoff 的阈值 (default 10)
#   PR_WATCH_ERROR_BACKOFF_SEC seconds to pause after error threshold (default 60)

set -uo pipefail
LOCKFILE=""
cleanup_own_lockfile() {
  [ -n "$LOCKFILE" ] && [ -f "$LOCKFILE" ] && \
    [ "$(cat "$LOCKFILE" 2>/dev/null)" = "$$" ] && \
    rm -f "$LOCKFILE" 2>/dev/null
  return 0
}
trap 'cleanup_own_lockfile' EXIT
trap 'cleanup_own_lockfile; exit 130' INT
trap 'cleanup_own_lockfile; exit 143' TERM
unset GITHUB_TOKEN || true

# Resolve the script's real directory (following symlinks) so sibling-script
# lookups for pr-ci-fix-trigger.sh / pr-resolve-trigger.sh keep working when
# watch-pr-loop.sh is invoked via a symlink (e.g. ${BDC_HOME:-$HOME/.bdc}/scripts/...).
# macOS bash 3.2 has no `readlink -f`, so walk the chain by hand.
_self="${BASH_SOURCE[0]}"
_depth=0
while [ -L "$_self" ]; do
  _depth=$((_depth + 1))
  if [ "$_depth" -gt 40 ]; then
    echo "watch-pr-loop: symlink chain exceeds 40 hops at $_self, aborting" >&2
    exit 1
  fi
  _target=$(readlink "$_self")
  case "$_target" in
    /*) _self="$_target" ;;
    *)  _self="$(dirname "$_self")/$_target" ;;
  esac
done
SCRIPT_DIR="$(cd "$(dirname "$_self")" && pwd)"
unset _self _target _depth

REPO="${1:?usage: watch-pr-loop.sh <repo> <pr-number>}"
PR="${2:?usage: watch-pr-loop.sh <repo> <pr-number>}"
INTERVAL="${WATCH_INTERVAL:-30}"
WATCH_IDLE_EXIT_SEC="${WATCH_IDLE_EXIT_SEC:-3600}"
WATCH_STALE_HEARTBEAT_SEC="${WATCH_STALE_HEARTBEAT_SEC:-1800}"
POST_MERGE_MAX_MIN="${POST_MERGE_MAX_MIN:-20}"
MAX_CONSECUTIVE_ERRORS="${MAX_CONSECUTIVE_ERRORS:-10}"
ERROR_BACKOFF_SEC="${PR_WATCH_ERROR_BACKOFF_SEC:-60}"
LOCKFILE="${LOCKFILE_PATH:-/tmp/watch-pr-${REPO//\//-}-${PR}.lock}"
case "$ERROR_BACKOFF_SEC" in ''|*[!0-9]*) ERROR_BACKOFF_SEC=60 ;; esac

claim_lockfile() {
  local existing_pid=""
  if [ -f "$LOCKFILE" ]; then
    existing_pid=$(cat "$LOCKFILE" 2>/dev/null || true)
    if [ "$existing_pid" = "$$" ]; then
      return 0
    fi
    case "$existing_pid" in
      ''|*[!0-9]*) ;;
      *)
        if kill -0 "$existing_pid" 2>/dev/null; then
          echo "watch-pr-loop: watcher already running for ${REPO}#${PR} (pid=$existing_pid)" >&2
          exit 0
        fi
        ;;
    esac
    rm -f "$LOCKFILE" 2>/dev/null || true
  fi
  echo "$$" > "$LOCKFILE" 2>/dev/null || true
}

claim_lockfile

OWNER="${REPO%%/*}"
REPO_NAME="${REPO##*/}"

echo "🔵 Watching ${REPO}#${PR}... (every ${INTERVAL}s, post-merge max ${POST_MERGE_MAX_MIN}min)"

PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"

last_fingerprint=""
first_iteration=true
consecutive_errors=0
last_change_ts=0
last_emit_ts=0
last_resolve_spawn_ts=0

# --- helpers ---

# emit_event — append a structured event to PR_EVENTS_FILE for cross-session
# pickup. Append uses O_APPEND which the kernel guarantees atomic for writes
# < PIPE_BUF (4096 bytes); our JSON lines are ~200 bytes so no lock needed.
emit_event() {
  local event_type="$1" payload="$2"
  local ts line
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  line=$(jq -nc --arg ts "$ts" --arg repo "$REPO" --argjson pr "$PR" \
    --arg type "$event_type" --arg payload "$payload" \
    '{ts:$ts, repo:$repo, pr:$pr, type:$type, payload:$payload}')
  mkdir -p "$(dirname "$PR_EVENTS_FILE")" 2>/dev/null || true
  echo "$line" >> "$PR_EVENTS_FILE"
  last_emit_ts=$(date +%s)
}

fetch_pr_state() {
  gh pr view "${PR}" --repo "${REPO}" \
    --json state,mergeable,mergeStateStatus,reviewDecision,statusCheckRollup,latestReviews,mergeCommit,mergedAt 2>/dev/null
}

fetch_unresolved_threads() {
  local query='query($owner: String!, $repo: String!, $pr: Int!) {
    repository(owner: $owner, name: $repo) {
      pullRequest(number: $pr) {
        reviewThreads(first: 50) {
          nodes { isResolved }
        }
      }
    }
  }'
  local json
  if ! json=$(gh api graphql -f query="$query" -F owner="$OWNER" -F repo="$REPO_NAME" -F pr="$PR" 2>/dev/null); then
    echo "0"
    return 1
  fi
  echo "$json" | jq '[.data.repository.pullRequest.reviewThreads.nodes[]? | select(.isResolved == false)] | length'
}

emit_status_lines() {
  # Args: pr_json unresolved
  local pr_json="$1" unresolved="$2"

  local mergeable merge_state review_decision
  mergeable=$(echo "$pr_json" | jq -r '.mergeable')
  merge_state=$(echo "$pr_json" | jq -r '.mergeStateStatus')
  review_decision=$(echo "$pr_json" | jq -r '.reviewDecision // "none"')

  local ci_failures
  ci_failures=$(echo "$pr_json" | jq '[.statusCheckRollup[]? | select(.conclusion == "FAILURE")] | length')
  local ci_failed_names
  ci_failed_names=$(echo "$pr_json" | jq -r '[.statusCheckRollup[]? | select(.conclusion == "FAILURE") | .name] | join(" / ")')

  [ "$ci_failures" -gt 0 ] && echo "- ❌ CI 失败: ${ci_failures} 个 check (${ci_failed_names})"
  [ "$review_decision" = "CHANGES_REQUESTED" ] && echo "- 🔵 review 要求修改 (CHANGES_REQUESTED)"
  [ "$review_decision" = "APPROVED" ] && echo "- 👍 review APPROVED"
  [ "$review_decision" = "REVIEW_REQUIRED" ] && echo "- 👀 等 review (REVIEW_REQUIRED)"
  [ "$unresolved" -gt 0 ] && echo "- 🚧 还有 ${unresolved} 条未 resolve 的 review thread"
  [ "$merge_state" = "BLOCKED" ] && echo "- 🚫 merge 被 block (条件未满足)"
  if [ "$merge_state" = "BLOCKED" ] && [ "$ci_failures" -eq 0 ] && [ "$unresolved" -eq 0 ] && \
     { [ "$review_decision" = "none" ] || [ "$review_decision" = "" ] || [ "$review_decision" = "APPROVED" ]; }; then
    echo "- 🔍 BLOCKED 但找不到具体阻塞信号（可能 conversation/required check 未达，看 web UI）"
  fi
  [ "$merge_state" = "DIRTY" ] && echo "- ⚠️ merge conflict (DIRTY)"
  [ "$merge_state" = "DRAFT" ] && echo "- 📝 PR 是 draft，merge 被禁 (DRAFT)"
  [ "$merge_state" = "BEHIND" ] && echo "- ⏪ 落后 base，需要 update branch (BEHIND)"
  [ "$merge_state" = "UNSTABLE" ] && echo "- 😬 可合并但 CI 不稳 (UNSTABLE)"
  [ "$merge_state" = "HAS_HOOKS" ] && echo "- ⏳ pre-merge hook 运行中 (HAS_HOOKS)"
  [ "$merge_state" = "UNKNOWN" ] && echo "- ❓ merge 状态未知 (UNKNOWN, GitHub 还在算)"
  [ "$merge_state" = "CLEAN" ] && [ "$ci_failures" -eq 0 ] && [ "$unresolved" -eq 0 ] && echo "- ✅ 所有条件就绪 (CLEAN)"
  [ "$mergeable" = "CONFLICTING" ] && echo "- ⚠️ mergeable=CONFLICTING"
}

emit_baseline() {
  local summary
  summary=$(emit_status_lines "$1" "$2")
  echo ""
  echo "📍 [${REPO}#${PR}] 当前状态 baseline"
  echo "$summary"
  emit_event "baseline" "$(echo "$summary" | tr '\n' '|')"
}

emit_state_change() {
  local summary
  summary=$(emit_status_lines "$1" "$2")
  echo ""
  echo "📍 [${REPO}#${PR}] state changed"
  echo "$summary"
  emit_event "state_change" "$(echo "$summary" | tr '\n' '|')"
}

format_stuck_duration() {
  local seconds="$1"
  local hours minutes
  hours=$((seconds / 3600))
  minutes=$(((seconds % 3600) / 60))
  echo "${hours}h ${minutes}m"
}

emit_stuck_reminder() {
  local duration="$1" summary payload
  summary=$(emit_status_lines "$2" "$3")
  payload="still stuck for ${duration} — $(echo "$summary" | tr '\n' '|')"
  echo ""
  echo "⏰ [${REPO}#${PR}] stuck reminder"
  echo "$summary"
  emit_event "stuck_reminder" "$payload"
}

emit_watch_idle_exit() {
  local payload
  payload="no state change for ${WATCH_IDLE_EXIT_SEC}s, watch stopped; resume with /watch-pr ${PR}"
  echo ""
  echo "⏰ [${REPO}#${PR}] ${payload}"
  emit_event "watch_idle_exit" "$payload"
}

# maybe_trigger_resolve — dispatcher: 按 PR 当前状态 spawn 对应 agent trigger.
# 两路分派 (互斥, 同时只 spawn 一个):
#   (1) CI 失败 → pr-ci-fix-trigger.sh
#   (2) CI 全绿 + BLOCKED/BEHIND + unresolved bot threads + 非 CHANGES_REQUESTED
#       → pr-resolve-trigger.sh
# 两个 trigger 共用 PR-级别 lockfile (/tmp/pr-agent-<slug>-<pr>.lock).
# 默认两个 trigger 都跑 dry-run, 切 live 须显式 export RESOLVE_DRY_RUN=0
# 和/或 CIFIX_DRY_RUN=0.
# Args: merge_state ci_failures review_decision unresolved
maybe_trigger_resolve() {
  local merge_state="$1" ci_failures="$2" review_decision="$3" unresolved="$4"

  [ "${RESOLVE_AUTO_TRIGGER:-1}" = "0" ] && return 0
  [ "$review_decision" = "CHANGES_REQUESTED" ] && return 0

  local now cooldown
  now=$(date +%s)
  cooldown="${RESOLVE_COOLDOWN_SEC:-300}"
  if [ "$last_resolve_spawn_ts" -gt 0 ] && [ $((now - last_resolve_spawn_ts)) -lt "$cooldown" ]; then
    return 0
  fi

  local trigger="" trigger_kind=""
  if [ "$ci_failures" -gt 0 ]; then
    trigger="$SCRIPT_DIR/pr-ci-fix-trigger.sh"
    trigger_kind="ci-fix"
  else
    case "$merge_state" in
      BLOCKED|BEHIND) ;;
      *) return 0 ;;
    esac
    [ "$unresolved" -lt 1 ] && return 0
    trigger="$SCRIPT_DIR/pr-resolve-trigger.sh"
    trigger_kind="review-resolve"
  fi

  if [ ! -x "$trigger" ]; then
    return 0
  fi

  local spawn_log="/tmp/pr-agent-spawn-${REPO//\//-}-${PR}.log"
  nohup bash "$trigger" "$REPO" "$PR" </dev/null >>"$spawn_log" 2>&1 &
  local pid=$!
  disown 2>/dev/null || true
  last_resolve_spawn_ts="$now"
  emit_event "auto_resolve_trigger" "spawned ${trigger_kind} pid=$pid log=$spawn_log"
}

watch_post_merge() {
  local merge_sha="$1"
  local max_iter=$((POST_MERGE_MAX_MIN * 2))  # 每轮 30s ⇒ 每分钟 2 轮
  local i

  for ((i = 1; i <= max_iter; i++)); do
    local runs_json
    if runs_json=$(gh run list --repo "$REPO" --branch main --commit "$merge_sha" \
                    --json databaseId,name,status,conclusion,url --limit 50 2>/dev/null); then
      # Check for failures (case-insensitive: GitHub returns lowercase, but match either)
      local failed
      failed=$(echo "$runs_json" | jq '[.[] | select((.conclusion // "" | ascii_upcase) == "FAILURE")]')
      if [ "$(echo "$failed" | jq 'length')" -gt 0 ]; then
        local fail_names
        fail_names=$(echo "$failed" | jq -r '[.[] | .name] | join(" / ")')
        echo ""
        echo "🔴 [${REPO} main] post-merge CI failed:"
        echo "$failed" | jq -r '.[] | "  - " + .name + "\n    " + .url'
        emit_event "post_merge_fail" "main CI failed: $fail_names"
        return 0
      fi
      # Check for completion
      local total in_progress
      total=$(echo "$runs_json" | jq 'length')
      in_progress=$(echo "$runs_json" | jq '[.[] | select(.status != "completed")] | length')
      if [ "$total" -gt 0 ] && [ "$in_progress" -eq 0 ]; then
        echo ""
        echo "✅ [${REPO} main] post-merge CI all passed (${total} runs)"
        emit_event "post_merge_pass" "main CI all passed (${total} runs)"
        return 0
      fi
    fi
    sleep "$INTERVAL"
  done

  echo ""
  echo "⏰ [${REPO} main] post-merge watch timeout (${POST_MERGE_MAX_MIN} min), 未发现失败"
  emit_event "post_merge_timeout" "post-merge watch timeout (${POST_MERGE_MAX_MIN} min)"
}

# --- main loop ---

while true; do
  if ! pr_json=$(fetch_pr_state) || [ -z "$pr_json" ]; then
    consecutive_errors=$((consecutive_errors + 1))
    echo "⚠️  fetch failed (${consecutive_errors}/${MAX_CONSECUTIVE_ERRORS}): gh pr view ${REPO}#${PR}" >&2
    if [ "$consecutive_errors" -ge "$MAX_CONSECUTIVE_ERRORS" ]; then
      echo "⚠️  ${MAX_CONSECUTIVE_ERRORS} consecutive errors; backing off ${ERROR_BACKOFF_SEC}s" >&2
      consecutive_errors=0
      sleep "$ERROR_BACKOFF_SEC"
      continue
    fi
    sleep "$INTERVAL"
    continue
  fi
  consecutive_errors=0

  state=$(echo "$pr_json" | jq -r '.state')
  unresolved=$(fetch_unresolved_threads)
  unresolved="${unresolved:-0}"

  ci_failures=$(echo "$pr_json" | jq '[.statusCheckRollup[]? | select(.conclusion == "FAILURE")] | length')
  review_count=$(echo "$pr_json" | jq '.latestReviews | length')
  mergeable=$(echo "$pr_json" | jq -r '.mergeable')
  merge_state=$(echo "$pr_json" | jq -r '.mergeStateStatus')
  review_decision=$(echo "$pr_json" | jq -r '.reviewDecision // "none"')

  fingerprint="${state}|${mergeable}|${merge_state}|${review_decision}|${ci_failures}|${review_count}|${unresolved}"
  now=$(date +%s)

  if [ "$first_iteration" = "true" ]; then
    emit_baseline "$pr_json" "$unresolved"
    last_fingerprint="$fingerprint"
    last_change_ts="$now"
    first_iteration=false
    maybe_trigger_resolve "$merge_state" "$ci_failures" "$review_decision" "$unresolved"
  elif [ "$fingerprint" != "$last_fingerprint" ]; then
    emit_state_change "$pr_json" "$unresolved"
    last_fingerprint="$fingerprint"
    last_change_ts="$now"
    maybe_trigger_resolve "$merge_state" "$ci_failures" "$review_decision" "$unresolved"
  else
    if [ "$state" = "OPEN" ] && \
       { [ "$merge_state" = "BLOCKED" ] || [ "$merge_state" = "DIRTY" ] || [ "$merge_state" = "BEHIND" ] || [ "$merge_state" = "CHANGES_REQUESTED" ] || [ "$merge_state" = "UNSTABLE" ] || [ "$review_decision" = "CHANGES_REQUESTED" ]; } && \
       [ $((now - last_emit_ts)) -gt "$WATCH_STALE_HEARTBEAT_SEC" ]; then
      emit_stuck_reminder "$(format_stuck_duration $((now - last_change_ts)))" "$pr_json" "$unresolved"
      now=$(date +%s)
    fi

    if [ $((now - last_change_ts)) -gt "$WATCH_IDLE_EXIT_SEC" ]; then
      emit_watch_idle_exit
      exit 0
    fi
  fi

  # Terminal states
  if [ "$state" = "MERGED" ]; then
    merge_sha=$(echo "$pr_json" | jq -r '.mergeCommit.oid // empty')
    merged_at=$(echo "$pr_json" | jq -r '.mergedAt // empty')
    echo ""
    echo "✅ [${REPO}#${PR}] MERGED at ${merged_at}. Now watching main for post-merge CI..."
    emit_event "merged" "merged at ${merged_at}"
    if [ -n "$merge_sha" ]; then
      watch_post_merge "$merge_sha"
    else
      echo "⚠️  mergeCommit.oid 为空, 跳过 post-merge watch"
      emit_event "post_merge_skip" "mergeCommit.oid empty"
    fi
    exit 0
  elif [ "$state" = "CLOSED" ]; then
    echo ""
    echo "🚪 [${REPO}#${PR}] closed without merge"
    emit_event "closed" "closed without merge"
    exit 0
  fi

  sleep "$INTERVAL"
done
