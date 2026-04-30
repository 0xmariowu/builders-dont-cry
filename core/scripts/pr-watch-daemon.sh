#!/usr/bin/env bash
# watch-pr-daemon.sh — single-process polling daemon (v7).
#
# Replaces the per-PR `watch-pr-loop.sh` fan-out:
#   v6: N PRs ⇒ N nohup processes ⇒ N×lockfiles ⇒ ~240 req/h × N
#   v7: 1 daemon, 1 daemon-lockfile, all PRs in one GraphQL+REST sweep
#
# Compatibility kept:
#   - per-PR lock /tmp/watch-pr-<slug>-<pr>.lock still written (pid =
#     daemon pid) so pr-events-flush.sh dashboard rendering is unchanged
#   - event schema unchanged (${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl append-only)
#   - resolve / ci-fix triggers unchanged (same env, same gates)
#
# Discovery rule each tick:
#   set = registered_PRs(state-dir/active/*.meta)
#         ∪ for each repo: gh pr list --author $GH_USER --state open
#   The union catches the open-then-merge-fast race: a PR registered at
#   push time stays under watch even if it leaves `pr list --open` before
#   we sweep.
#
# State layout: $PR_WATCH_STATE_DIR (default ${BDC_HOME:-$HOME/.bdc}/watch-pr-state/)
#   active/<slug>.meta        — JSON: {repo, pr, first_seen, reason}
#   fingerprints/<slug>.fp    — last fingerprint string
#   post_merge/<slug>.json    — {merge_sha, start_ts} until pass/fail/timeout
#
# Env (all optional):
#   PR_AUTOMATION_REPOS       space-sep "owner/repo …"  (default 4 active)
#   PR_AUTOMATION_GH_USER     default "github-user"
#   WATCH_INTERVAL            seconds per tick          (default 30)
#   POST_MERGE_MAX_MIN        post-merge CI deadline    (default 20)
#   STUCK_REMINDER_SEC        seconds before stuck ping  (default 1800)
#   MAX_CONSECUTIVE_ERRORS    fetch failures before backoff (default 10)
#   PR_WATCH_ERROR_BACKOFF_SEC seconds to pause polling after error threshold (default 60)
#   PR_WATCH_DAEMON_LOCK      lockfile path             (default /tmp/pr-automation-daemon.lock)
#   PR_WATCH_STATE_DIR        state dir                 (default ${BDC_HOME:-$HOME/.bdc}/watch-pr-state)
#   PR_EVENTS_FILE            jsonl path                (default ${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl)
#   PR_WATCH_LOCK_DIR         per-PR lock dir           (default /tmp)
#   RESOLVE_AUTO_TRIGGER      0=disable agent spawn     (default 1)
#   DAEMON_MAX_TICKS          stop after N ticks (test) (default unbounded)

set -uo pipefail
unset GITHUB_TOKEN || true

REPOS="${PR_AUTOMATION_REPOS:-}"
GH_USER="${PR_AUTOMATION_GH_USER:-github-user}"
INTERVAL="${WATCH_INTERVAL:-30}"
POST_MERGE_MAX_MIN="${POST_MERGE_MAX_MIN:-20}"
STUCK_REMINDER_SEC="${STUCK_REMINDER_SEC:-1800}"
MAX_CONSECUTIVE_ERRORS="${MAX_CONSECUTIVE_ERRORS:-10}"
ERROR_BACKOFF_SEC="${PR_WATCH_ERROR_BACKOFF_SEC:-60}"
DAEMON_LOCK="${PR_WATCH_DAEMON_LOCK:-/tmp/pr-automation-daemon.lock}"
STATE_DIR="${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}"
PR_EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"
LOCK_DIR="${PR_WATCH_LOCK_DIR:-/tmp}"
RESOLVE_COOLDOWN_SEC="${RESOLVE_COOLDOWN_SEC:-300}"
MAX_TICKS="${DAEMON_MAX_TICKS:-0}"  # 0 = unbounded
DIRTY_FILE="${PR_WATCH_DIRTY_FILE:-${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.jsonl}"
DIRTY_CURSOR="${PR_WATCH_DIRTY_CURSOR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.cursor}"
case "$ERROR_BACKOFF_SEC" in ''|*[!0-9]*) ERROR_BACKOFF_SEC=60 ;; esac

# Resolve sibling-script dir (handle symlinks; macOS bash 3.2 has no readlink -f)
_self="${BASH_SOURCE[0]}"; _depth=0
while [ -L "$_self" ]; do
  _depth=$((_depth + 1)); [ "$_depth" -gt 40 ] && { echo "symlink loop" >&2; exit 1; }
  _target=$(readlink "$_self")
  case "$_target" in /*) _self="$_target" ;; *) _self="$(dirname "$_self")/$_target" ;; esac
done
SCRIPT_DIR="$(cd "$(dirname "$_self")" && pwd)"
export DAEMON_SCRIPT_PATH="$_self"
unset _target _depth

mkdir -p "$STATE_DIR/active" "$STATE_DIR/fingerprints" "$STATE_DIR/post_merge" "$STATE_DIR/last_change"
mkdir -p "$(dirname "$PR_EVENTS_FILE")"

is_uint() {
  case "${1:-}" in
    ""|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

file_mtime_epoch() {
  local out
  if out=$(stat -f '%m' "$1" 2>/dev/null) && is_uint "$out"; then
    echo "$out"
    return
  fi
  if out=$(stat -c '%Y' "$1" 2>/dev/null) && is_uint "$out"; then
    echo "$out"
    return
  fi
  echo ""
}

# --- single-instance lock ---
if [ -f "$DAEMON_LOCK" ]; then
  prev_pid=$(cat "$DAEMON_LOCK" 2>/dev/null || echo "")
  if [ -n "$prev_pid" ] && kill -0 "$prev_pid" 2>/dev/null; then
    echo "watch-pr-daemon: another instance already running (pid=$prev_pid)" >&2
    exit 0
  fi
  rm -f "$DAEMON_LOCK"
fi
echo "$$" > "$DAEMON_LOCK"
daemon_mtime=$(file_mtime_epoch "$_self")
echo "$daemon_mtime" > "$STATE_DIR/daemon-version.ts"
unset daemon_mtime _self

cleanup_daemon() {
  # Drop only the daemon-lock. Leave per-PR locks so the next daemon
  # tick (after launchd / ensure-daemon respawn) can rewrite them with
  # its own pid; flush-hook gates on `kill -0 pid` so a stale lock
  # whose pid is dead is filtered out automatically.
  if [ -f "$DAEMON_LOCK" ] && [ "$(cat "$DAEMON_LOCK" 2>/dev/null)" = "$$" ]; then
    rm -f "$DAEMON_LOCK"
  fi
}
trap 'cleanup_daemon' EXIT
trap 'cleanup_daemon; exit 130' INT
trap 'cleanup_daemon; exit 143' TERM

# --- helpers ---

slugify() { echo "${1//\//-}"; }

is_ignored() {
  # args: repo pr
  local repo="$1" pr="$2" slug
  slug="${repo//\//-}"
  [ -f "${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}/ignored/${slug}-${pr}.json" ]
}

emit_event() {
  local repo="$1" pr="$2" event_type="$3" payload="$4"
  local ts line
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  line=$(jq -nc --arg ts "$ts" --arg repo "$repo" --argjson pr "$pr" \
    --arg type "$event_type" --arg payload "$payload" \
    '{ts:$ts, repo:$repo, pr:$pr, type:$type, payload:$payload}') || return 0
  echo "$line" >> "$PR_EVENTS_FILE"
}

fetch_pr_state() {
  local repo="$1" pr="$2"
  gh pr view "$pr" --repo "$repo" \
    --json state,mergeable,mergeStateStatus,reviewDecision,statusCheckRollup,latestReviews,mergeCommit,mergedAt 2>/dev/null
}

fetch_unresolved_threads() {
  local repo="$1" pr="$2" owner="${repo%%/*}" name="${repo##*/}"
  local q='query($owner:String!,$repo:String!,$pr:Int!){repository(owner:$owner,name:$repo){pullRequest(number:$pr){reviewThreads(first:50){nodes{isResolved}}}}}'
  local json
  if ! json=$(gh api graphql -f query="$q" -F owner="$owner" -F repo="$name" -F pr="$pr" 2>/dev/null); then
    echo "0"; return 1
  fi
  echo "$json" | jq '[.data.repository.pullRequest.reviewThreads.nodes[]?|select(.isResolved==false)]|length'
}

emit_status_lines() {
  # Same renderer as watch-pr-loop.sh — kept compatible so flush-hook
  # infer_stage() pattern matches still work.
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

maybe_trigger() {
  local repo="$1" pr="$2" merge_state="$3" ci_failures="$4" review_decision="$5" unresolved="$6"
  local slug; slug=$(slugify "$repo")

  [ "${RESOLVE_AUTO_TRIGGER:-1}" = "0" ] && return 0
  [ "$review_decision" = "CHANGES_REQUESTED" ] && return 0

  local cooldown_file="$STATE_DIR/cooldown-${slug}-${pr}"
  local now; now=$(date +%s)
  if [ -f "$cooldown_file" ]; then
    local last; last=$(cat "$cooldown_file" 2>/dev/null || echo 0)
    [ $((now - last)) -lt "$RESOLVE_COOLDOWN_SEC" ] && return 0
  fi

  local trigger="" kind=""
  if [ "$ci_failures" -gt 0 ]; then
    trigger="$SCRIPT_DIR/pr-ci-fix-trigger.sh"; kind="ci-fix"
  else
    case "$merge_state" in BLOCKED|BEHIND) ;; *) return 0 ;; esac
    [ "$unresolved" -lt 1 ] && return 0
    trigger="$SCRIPT_DIR/pr-resolve-trigger.sh"; kind="review-resolve"
  fi

  [ -x "$trigger" ] || return 0
  local spawn_log="/tmp/pr-agent-spawn-${slug}-${pr}.log"
  nohup bash "$trigger" "$repo" "$pr" </dev/null >>"$spawn_log" 2>&1 &
  local pid=$!
  disown 2>/dev/null || true
  echo "$now" > "$cooldown_file"
  emit_event "$repo" "$pr" "auto_resolve_trigger" "spawned ${kind} pid=$pid log=$spawn_log"
}

consume_dirty_markers() {
  # Output: lines of "repo<TAB>pr" for PRs whose webhook signal we have
  # not yet processed. Advances DIRTY_CURSOR to EOF after read so the
  # same delivery is not re-processed next tick. Webhook server appends
  # JSON lines to DIRTY_FILE via O_APPEND (atomic per line < PIPE_BUF).
  [ -f "$DIRTY_FILE" ] || return 0
  local cursor=0
  [ -f "$DIRTY_CURSOR" ] && cursor=$(cat "$DIRTY_CURSOR" 2>/dev/null || echo 0)
  cursor="${cursor:-0}"
  local size; size=$(wc -c < "$DIRTY_FILE" | tr -d ' ')
  if [ "$cursor" -ge "$size" ]; then
    return 0
  fi
  tail -c "+$((cursor + 1))" "$DIRTY_FILE" | while IFS= read -r line; do
    [ -z "$line" ] && continue
    [ "${line:0:1}" = "{" ] || continue
    local repo pr
    repo=$(echo "$line" | jq -r '.repo // empty' 2>/dev/null)
    pr=$(echo "$line" | jq -r '.pr // 0' 2>/dev/null)
    [ -z "$repo" ] && continue
    [ "${pr:-0}" -le 0 ] && continue   # repo-only signals are no-ops here
    echo -e "${repo}\t${pr}"
  done
  printf '%s' "$size" > "$DIRTY_CURSOR"
}

discover_prs() {
  # Output: lines of "repo<TAB>pr"
  {
    # Source 1: registered PRs from state-dir/active
    shopt -s nullglob 2>/dev/null || true
    for meta in "$STATE_DIR"/active/*.meta; do
      [ -f "$meta" ] || continue
      jq -r '"\(.repo)\t\(.pr)"' "$meta" 2>/dev/null
    done
    # Source 2: each active repo's open PRs by GH_USER
    for repo in $REPOS; do
      gh pr list --repo "$repo" --author "$GH_USER" --state open \
        --json number -q '.[].number' 2>/dev/null \
        | while read -r pr; do
            [ -n "$pr" ] && echo -e "${repo}\t${pr}"
          done
    done
  } | while IFS=$'\t' read -r r p; do
    [ -z "$r" ] || [ -z "$p" ] && continue
    printf '%s\t%s\n' "$r" "$p"
  done
}

process_pr() {
  local repo="$1" pr="$2"
  if is_ignored "$repo" "$pr"; then
    finalize_ignored_pr "$repo" "$pr"
    return 0
  fi

  local slug; slug=$(slugify "$repo")
  local fp_file="$STATE_DIR/fingerprints/${slug}-${pr}.fp"
  local last_change_file="$STATE_DIR/last_change/${slug}-${pr}.ts"
  local last_stuck_file="$STATE_DIR/last_change/${slug}-${pr}.stuck"
  local meta_file="$STATE_DIR/active/${slug}-${pr}.meta"
  local lock_file="$LOCK_DIR/watch-pr-${slug}-${pr}.lock"
  local post_merge_file="$STATE_DIR/post_merge/${slug}-${pr}.json"

  # Maintain per-PR lock (flush-hook compatibility)
  echo "$$" > "$lock_file" 2>/dev/null || true

  # If this PR is in post-merge phase, handle separately and return
  if [ -f "$post_merge_file" ]; then
    handle_post_merge "$repo" "$pr" "$post_merge_file"
    return 0
  fi

  local pr_json
  if ! pr_json=$(fetch_pr_state "$repo" "$pr") || [ -z "$pr_json" ]; then
    return 1
  fi

  local state mergeable merge_state review_decision ci_failures review_count unresolved
  state=$(echo "$pr_json" | jq -r '.state')
  mergeable=$(echo "$pr_json" | jq -r '.mergeable')
  merge_state=$(echo "$pr_json" | jq -r '.mergeStateStatus')
  review_decision=$(echo "$pr_json" | jq -r '.reviewDecision // "none"')
  ci_failures=$(echo "$pr_json" | jq '[.statusCheckRollup[]?|select(.conclusion=="FAILURE")]|length')
  review_count=$(echo "$pr_json" | jq '.latestReviews | length')
  unresolved=$(fetch_unresolved_threads "$repo" "$pr"); unresolved="${unresolved:-0}"

  local fingerprint="${state}|${mergeable}|${merge_state}|${review_decision}|${ci_failures}|${review_count}|${unresolved}"
  local last_fp=""
  [ -f "$fp_file" ] && last_fp=$(cat "$fp_file" 2>/dev/null)
  local now; now=$(date +%s)

  if [ -z "$last_fp" ]; then
    local summary; summary=$(emit_status_lines "$pr_json" "$unresolved")
    emit_event "$repo" "$pr" "baseline" "$(echo "$summary" | tr '\n' '|')"
    echo "$fingerprint" > "$fp_file"
    echo "$now" > "$last_change_file"
    maybe_trigger "$repo" "$pr" "$merge_state" "$ci_failures" "$review_decision" "$unresolved"
  elif [ "$fingerprint" != "$last_fp" ]; then
    local summary; summary=$(emit_status_lines "$pr_json" "$unresolved")
    emit_event "$repo" "$pr" "state_change" "$(echo "$summary" | tr '\n' '|')"
    echo "$fingerprint" > "$fp_file"
    echo "$now" > "$last_change_file"
    maybe_trigger "$repo" "$pr" "$merge_state" "$ci_failures" "$review_decision" "$unresolved"
  elif [ "$state" = "OPEN" ]; then
    local last_change_ts stuck_for last_stuck_emit_ts should_emit_stuck minutes
    last_change_ts=$(cat "$last_change_file" 2>/dev/null || echo "")
    if ! is_uint "$last_change_ts"; then
      last_change_ts=$(file_mtime_epoch "$fp_file")
      is_uint "$last_change_ts" || last_change_ts="$now"
      echo "$last_change_ts" > "$last_change_file"
    fi

    stuck_for=$((now - last_change_ts))
    if [ "$stuck_for" -ge "$STUCK_REMINDER_SEC" ]; then
      should_emit_stuck=0
      last_stuck_emit_ts=$(cat "$last_stuck_file" 2>/dev/null || echo "")
      if ! is_uint "$last_stuck_emit_ts" || [ $((now - last_stuck_emit_ts)) -ge "$STUCK_REMINDER_SEC" ]; then
        should_emit_stuck=1
      fi
      if [ "$should_emit_stuck" -eq 1 ]; then
        minutes=$((stuck_for / 60))
        emit_event "$repo" "$pr" "stuck_reminder" "stuck for ${minutes}m without state change"
        echo "$now" > "$last_stuck_file"
      fi
    fi
  fi

  # Terminal handling
  if [ "$state" = "MERGED" ]; then
    local merge_sha merged_at
    merge_sha=$(echo "$pr_json" | jq -r '.mergeCommit.oid // empty')
    merged_at=$(echo "$pr_json" | jq -r '.mergedAt // empty')
    emit_event "$repo" "$pr" "merged" "merged at ${merged_at}"
    if [ -n "$merge_sha" ]; then
      jq -nc --arg sha "$merge_sha" --argjson start "$(date +%s)" \
        '{merge_sha:$sha, start_ts:$start}' > "$post_merge_file"
    else
      emit_event "$repo" "$pr" "post_merge_skip" "mergeCommit.oid empty"
      finalize_pr "$repo" "$pr"
    fi
  elif [ "$state" = "CLOSED" ]; then
    emit_event "$repo" "$pr" "closed" "closed without merge"
    finalize_pr "$repo" "$pr"
  fi
}

handle_post_merge() {
  local repo="$1" pr="$2" pmf="$3"
  local slug; slug=$(slugify "$repo")
  local merge_sha start_ts now elapsed
  merge_sha=$(jq -r '.merge_sha' "$pmf" 2>/dev/null)
  start_ts=$(jq -r '.start_ts' "$pmf" 2>/dev/null)
  now=$(date +%s)
  elapsed=$((now - start_ts))

  local runs_json
  if runs_json=$(gh run list --repo "$repo" --branch main --commit "$merge_sha" \
                  --json databaseId,name,status,conclusion,url --limit 50 2>/dev/null); then
    local failed total in_progress
    failed=$(echo "$runs_json" | jq '[.[]|select((.conclusion // "" | ascii_upcase)=="FAILURE")]')
    if [ "$(echo "$failed" | jq 'length')" -gt 0 ]; then
      local fail_names
      fail_names=$(echo "$failed" | jq -r '[.[].name]|join(" / ")')
      emit_event "$repo" "$pr" "post_merge_fail" "main CI failed: $fail_names"
      finalize_pr "$repo" "$pr"
      return 0
    fi
    total=$(echo "$runs_json" | jq 'length')
    in_progress=$(echo "$runs_json" | jq '[.[]|select(.status!="completed")]|length')
    if [ "$total" -gt 0 ] && [ "$in_progress" -eq 0 ]; then
      emit_event "$repo" "$pr" "post_merge_pass" "main CI all passed (${total} runs)"
      finalize_pr "$repo" "$pr"
      return 0
    fi
  fi

  if [ "$elapsed" -gt $((POST_MERGE_MAX_MIN * 60)) ]; then
    emit_event "$repo" "$pr" "post_merge_timeout" "post-merge watch timeout (${POST_MERGE_MAX_MIN} min)"
    finalize_pr "$repo" "$pr"
  fi
}

finalize_pr() {
  local repo="$1" pr="$2"
  local slug; slug=$(slugify "$repo")
  rm -f "$STATE_DIR/active/${slug}-${pr}.meta" \
        "$STATE_DIR/fingerprints/${slug}-${pr}.fp" \
        "$STATE_DIR/last_change/${slug}-${pr}.ts" \
        "$STATE_DIR/last_change/${slug}-${pr}.stuck" \
        "$STATE_DIR/post_merge/${slug}-${pr}.json" \
        "$STATE_DIR/cooldown-${slug}-${pr}"
  local lock_file="$LOCK_DIR/watch-pr-${slug}-${pr}.lock"
  [ -f "$lock_file" ] && [ "$(cat "$lock_file" 2>/dev/null)" = "$$" ] && rm -f "$lock_file"
}

finalize_ignored_pr() {
  local repo="$1" pr="$2"
  local slug; slug=$(slugify "$repo")
  rm -f "$STATE_DIR/active/${slug}-${pr}.meta" \
        "$STATE_DIR/fingerprints/${slug}-${pr}.fp" \
        "$STATE_DIR/last_change/${slug}-${pr}.ts" \
        "$STATE_DIR/last_change/${slug}-${pr}.stuck" \
        "$STATE_DIR/post_merge/${slug}-${pr}.json" \
        "$STATE_DIR/cooldown-${slug}-${pr}"
  local lock_file="$LOCK_DIR/watch-pr-${slug}-${pr}.lock"
  [ -f "$lock_file" ] && [ "$(cat "$lock_file" 2>/dev/null)" = "$$" ] && rm -f "$lock_file"
}

# --- main loop ---

echo "🟢 watch-pr-daemon started pid=$$ interval=${INTERVAL}s state=$STATE_DIR" >&2
consecutive_errors=0
error_backoff_until=0
tick=0

while true; do
  tick=$((tick + 1))

  now_epoch=$(date +%s)
  if [ "$error_backoff_until" -gt "$now_epoch" ]; then
    if [ "$MAX_TICKS" -gt 0 ] && [ "$tick" -ge "$MAX_TICKS" ]; then
      echo "🟡 daemon: reached MAX_TICKS=$MAX_TICKS, exiting" >&2
      exit 0
    fi
    sleep "$INTERVAL"
    continue
  fi

  # Collect unique (repo, pr) pairs. Dirty markers (webhook hints) are
  # processed first inside the same tick — same code path, just an
  # additional source. They do NOT replace polling; they collapse the
  # 30s wait to ~immediate.
  pairs=$( { consume_dirty_markers; discover_prs; } | sort -u )

  if [ -z "$pairs" ]; then
    : # nothing to watch this tick
  else
    while IFS=$'\t' read -r repo pr; do
      [ -z "$repo" ] || [ -z "$pr" ] && continue
      if ! process_pr "$repo" "$pr"; then
        consecutive_errors=$((consecutive_errors + 1))
        if [ "$consecutive_errors" -ge "$MAX_CONSECUTIVE_ERRORS" ]; then
          error_backoff_until=$(($(date +%s) + ERROR_BACKOFF_SEC))
          echo "⚠️ daemon: ${MAX_CONSECUTIVE_ERRORS} consecutive errors; backing off ${ERROR_BACKOFF_SEC}s" >&2
          consecutive_errors=0
          break
        fi
      else
        consecutive_errors=0
      fi
    done <<<"$pairs"
  fi

  if [ "$MAX_TICKS" -gt 0 ] && [ "$tick" -ge "$MAX_TICKS" ]; then
    echo "🟡 daemon: reached MAX_TICKS=$MAX_TICKS, exiting" >&2
    exit 0
  fi

  sleep "$INTERVAL"
done
