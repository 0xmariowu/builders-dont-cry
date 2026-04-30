#!/usr/bin/env bash
# pr-events-flush.sh — UserPromptSubmit hook (v6: status board)
#
# Output model: dashboard + diff, not changelog.
#
# Each prompt renders the CURRENT state of all live watchers (one row per
# PR), plus a compact diff of events that landed since the last prompt.
# Replaces the v5 "tail unread events" model that produced repetitive
# append-style output where the same fingerprint kept getting re-printed.
#
# Sources:
#   /tmp/watch-pr-<repo-slug>-<pr>.lock — live-watcher PID files
#   ${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl           — append-only event log
#   ${BDC_HOME:-$HOME/.bdc}/pr-events.cursor          — byte offset of last flush
#
# Silent unless there is something to show. Bounded output.

set -uo pipefail

EVENTS_FILE="${PR_EVENTS_FILE:-${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl}"
CURSOR_FILE="${PR_EVENTS_CURSOR:-${BDC_HOME:-$HOME/.bdc}/pr-events.cursor}"
LOCK_DIR="${PR_EVENTS_LOCK:-/tmp/pr-events-flush.lock}"
WATCH_LOCK_GLOB="${PR_WATCH_LOCK_GLOB:-/tmp/watch-pr-*.lock}"
AGENT_LOCK_DIR="${PR_AGENT_LOCK_DIR:-/tmp}"
MAX_DIFF_ROWS="${PR_EVENTS_MAX:-10}"
EVENT_LOOKBACK_LINES="${PR_EVENTS_LOOKBACK_LINES:-5000}"
MAX_DIFF_BYTES="${PR_EVENTS_MAX_DIFF_BYTES:-1048576}"
case "$EVENT_LOOKBACK_LINES" in ''|*[!0-9]*) EVENT_LOOKBACK_LINES=5000 ;; esac
case "$MAX_DIFF_BYTES" in ''|*[!0-9]*) MAX_DIFF_BYTES=1048576 ;; esac

# Hook fires on every prompt; if a previous flush is still in flight, skip.
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  exit 0
fi
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

now_epoch=$(date +%s)

# --- helpers ---

is_uint() {
  case "${1:-}" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

file_mtime_epoch() {
  local path="$1" out
  if out=$(stat -f '%m' "$path" 2>/dev/null) && is_uint "$out"; then
    echo "$out"
    return
  fi
  if out=$(stat -c '%Y' "$path" 2>/dev/null) && is_uint "$out"; then
    echo "$out"
    return
  fi
  echo "$now_epoch"
}

recent_events() {
  [ -f "$EVENTS_FILE" ] || return 0
  tail -n "$EVENT_LOOKBACK_LINES" "$EVENTS_FILE" 2>/dev/null \
    || cat "$EVENTS_FILE" 2>/dev/null
}

# infer_stage <payload> <type> → "<icon>|<short_status>"
# Maps watch-loop output strings to a single dashboard cell. Order matters:
# more specific signals (CI failure, conflict) win over generic BLOCKED.
infer_stage() {
  local payload="$1" type="$2" n
  case "$type" in
    merged)             echo "✓|merged · post-merge CI 中"; return ;;
    closed)             echo "🚪|closed"; return ;;
    post_merge_pass)    echo "✓|main CI 全绿"; return ;;
    post_merge_fail)    echo "🔴|main CI 失败"; return ;;
    post_merge_timeout) echo "⏰|post-merge timeout"; return ;;
    post_merge_skip)    echo "⏰|post-merge skipped"; return ;;
    watch_idle_exit)    echo "💤|idle exit"; return ;;
    watch_ignored)      echo "🛑|stopped: ${payload#manual stop: }"; return ;;
    watch_unignored)    echo "▶|resumed"; return ;;
    auto_resolve_trigger)        echo "🤖|spawned resolve agent"; return ;;
    auto_resolve_skip_sensitive) echo "⚠|sensitive thread → 转人工"; return ;;
    auto_ci_fix_skip_sensitive_workflow) echo "⚠|sensitive workflow → 转人工"; return ;;
    stuck_reminder)
      ;;
  esac
  if echo "$payload" | grep -q '❌ CI 失败'; then
    n=$(echo "$payload" | grep -oE '[0-9]+ 个 check' | head -1 | grep -oE '^[0-9]+')
    echo "🔴|CI 失败 ${n:-?} check"; return
  fi
  if echo "$payload" | grep -qE '(merge conflict|CONFLICTING)'; then
    echo "⚠|conflict"; return
  fi
  if echo "$payload" | grep -q '⏪'; then
    echo "⏪|落后 base"; return
  fi
  if echo "$payload" | grep -q '🚧 还有'; then
    n=$(echo "$payload" | grep -oE '[0-9]+ 条未 resolve' | grep -oE '^[0-9]+')
    echo "🟡|${n:-?} 条未 resolve"; return
  fi
  if echo "$payload" | grep -q '✅ 所有条件就绪'; then
    echo "🟢|ready"; return
  fi
  if echo "$payload" | grep -q '😬'; then
    echo "😬|UNSTABLE"; return
  fi
  if echo "$payload" | grep -q '⏳ pre-merge hook 运行中'; then
    echo "⏳|pre-merge hook"; return
  fi
  if echo "$payload" | grep -q 'UNKNOWN'; then
    echo "❓|计算中"; return
  fi
  if echo "$payload" | grep -q '📝 PR 是 draft'; then
    echo "📝|draft"; return
  fi
  if echo "$payload" | grep -q '🔵 review 要求修改'; then
    echo "🔵|CHANGES_REQUESTED"; return
  fi
  if echo "$payload" | grep -q '👀 等 review'; then
    echo "👀|等 review"; return
  fi
  if echo "$payload" | grep -q '🚫 merge 被 block'; then
    echo "🟡|blocked · 信号未明"; return
  fi
  if [ "$type" = "stuck_reminder" ]; then
    echo "⏰|stuck reminder"; return
  fi
  echo "·|—"
}

# agent_alive_for <repo> <pr>
# Returns success when the PR-level agent lock exists and points at a live PID.
agent_alive_for() {
  local repo="$1" pr="$2" slug lock pid
  slug="${repo//\//-}"
  lock="${AGENT_LOCK_DIR}/pr-agent-${slug}-${pr}.lock"
  [ -f "$lock" ] || return 1
  pid=$(cat "$lock" 2>/dev/null || true)
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null
}

# infer_action_tag <repo> <pr> <payload> <type> → "<tag>"
# The tag is for the active dashboard only. It tells the AI whether a row
# needs user action, is already being handled, is terminal, or is just waiting.
infer_action_tag() {
  local repo="$1" pr="$2" payload="$3" type="$4"

  case "$type" in
    watch_ignored)
      echo "done"; return ;;
  esac

  case "$type" in
    auto_resolve_skip_sensitive|auto_ci_fix_skip_sensitive_workflow|\
    auto_resolve_skip_max_attempts|auto_ci_fix_skip_max_attempts|\
    post_merge_fail)
      echo "human_action_required"; return ;;
  esac
  if echo "$payload" | grep -qE '(merge conflict|CONFLICTING)'; then
    echo "human_action_required"; return
  fi
  if echo "$payload" | grep -q 'CHANGES_REQUESTED'; then
    echo "human_action_required"; return
  fi

  case "$type" in
    merged|post_merge_pass|closed)
      echo "done"; return ;;
  esac
  if echo "$payload" | grep -Fq '✅ 所有条件就绪 (CLEAN)' \
      && ! echo "$payload" | grep -q '❌ CI 失败'; then
    echo "done"; return
  fi

  if agent_alive_for "$repo" "$pr"; then
    echo "auto_handling"; return
  fi

  case "$type" in
    baseline|state_change|stuck_reminder)
      echo "in_progress"; return ;;
  esac
  echo "watching"
}

# format_age <epoch_then> → "12s" / "8m" / "2h14m"
format_age() {
  local then="$1" diff
  if ! is_uint "$then" || [ "$then" -le 0 ]; then
    then="$now_epoch"
  fi
  diff=$((now_epoch - then))
  [ "$diff" -lt 0 ] && diff=0
  if [ "$diff" -lt 60 ]; then
    echo "${diff}s"
  elif [ "$diff" -lt 3600 ]; then
    echo "$((diff / 60))m"
  else
    echo "$((diff / 3600))h$(((diff % 3600) / 60))m"
  fi
}

# iso_to_epoch <iso8601_z> → seconds (BSD date)
iso_to_epoch() {
  local iso="$1"
  date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$iso" +%s 2>/dev/null \
    || date -u -d "$iso" +%s 2>/dev/null \
    || echo 0
}

# latest_event_for <repo> <pr> → newest matching jsonl line, or empty
latest_event_for() {
  local repo="$1" pr="$2"
  [ -f "$EVENTS_FILE" ] || return 0
  recent_events \
    | grep -F "\"repo\":\"${repo}\"" \
    | grep -F "\"pr\":${pr}," \
    | jq -c 'select(.type as $type | [
        "baseline",
        "state_change",
        "merged",
        "closed",
        "post_merge_pass",
        "post_merge_fail",
        "post_merge_timeout",
        "post_merge_skip",
        "stuck_reminder",
        "watch_idle_exit",
        "watch_ignored",
        "auto_resolve_skip_sensitive",
        "auto_ci_fix_skip_sensitive_workflow",
        "auto_resolve_skip_max_attempts",
        "auto_ci_fix_skip_max_attempts"
      ] | index($type))' 2>/dev/null \
    | tail -1
}

# action_count_for <repo> <pr> → "<resolve_spawns> <ci_fix_spawns>"
# Counts how many resolve / ci-fix agents the watch has actually launched
# for this PR (skip_sensitive / skip_locked / dry_run not counted — only
# real spawns). Lets the AI see "watch already acted N times" without
# tailing events.jsonl.
action_count_for() {
  local repo="$1" pr="$2" r=0 c=0
  if [ -f "$EVENTS_FILE" ]; then
    r=$(recent_events \
        | grep -F "\"repo\":\"${repo}\"" \
        | grep -F "\"pr\":${pr}," \
        | grep -c '"type":"auto_resolve_spawned"' || true)
    c=$(recent_events \
        | grep -F "\"repo\":\"${repo}\"" \
        | grep -F "\"pr\":${pr}," \
        | grep -c '"type":"auto_ci_fix_spawned"' || true)
  fi
  echo "${r:-0} ${c:-0}"
}

# --- step 1: collect live watchers ---
live_watchers=""
shopt -s nullglob 2>/dev/null || true
for lock in $WATCH_LOCK_GLOB; do
  [ -f "$lock" ] || continue
  pid=$(cat "$lock" 2>/dev/null)
  [ -z "$pid" ] && continue
  kill -0 "$pid" 2>/dev/null || continue
  base=$(basename "$lock" .lock)
  stripped="${base#watch-pr-}"
  pr="${stripped##*-}"
  case "$pr" in
    ''|*[!0-9]*) continue ;;
  esac
  repo_slug="${stripped%-*}"
  # repo slug uses "-" between owner and name (auto-watch substitutes "/" → "-")
  repo="${repo_slug/-//}"
  mtime=$(file_mtime_epoch "$lock")
  live_watchers+="${repo}	${pr}	${mtime}"$'\n'
done

# --- step 2: render dashboard rows ---
dashboard_rows=""
active_count=0
while IFS=$'\t' read -r repo pr lock_mtime; do
  [ -z "$repo" ] && continue
  active_count=$((active_count + 1))
  latest=$(latest_event_for "$repo" "$pr")
  type="watching"
  payload=""
  age_epoch="$lock_mtime"
  if [ -n "$latest" ]; then
    if { read -r ev_ts; read -r ev_type; read -r ev_payload; } < <(echo "$latest" | jq -r '.ts, .type, .payload' 2>/dev/null); then
      ts="$ev_ts"; type="$ev_type"; payload="$ev_payload"
      iso_epoch=$(iso_to_epoch "$ts")
      [ "$iso_epoch" -gt 0 ] && age_epoch="$iso_epoch"
    fi
  fi
  age=$(format_age "$age_epoch")
  cell=$(infer_stage "$payload" "$type")
  icon="${cell%%|*}"
  status="${cell#*|}"
  short_repo="${repo##*/}"
  read -r r_count c_count <<<"$(action_count_for "$repo" "$pr")"
  agent_suffix=""
  if [ "$((r_count + c_count))" -gt 0 ]; then
    parts=""
    [ "$r_count" -gt 0 ] && parts="R${r_count}"
    [ "$c_count" -gt 0 ] && parts="${parts:+${parts} }CI${c_count}"
    agent_suffix=" · 🤖${parts}"
  fi
  action_tag=$(infer_action_tag "$repo" "$pr" "$payload" "$type")
  dashboard_rows+="  ${icon} ${short_repo}#${pr}  ${status} · ${age}${agent_suffix} [${action_tag}]"$'\n'
done <<<"$live_watchers"

# --- step 3: compute diff from cursor ---
cursor=0
[ -f "$CURSOR_FILE" ] && cursor=$(cat "$CURSOR_FILE" 2>/dev/null || echo 0)
cursor="${cursor:-0}"
is_uint "$cursor" || cursor=0
file_size=0
[ -f "$EVENTS_FILE" ] && file_size=$(wc -c < "$EVENTS_FILE" | tr -d ' ')
is_uint "$file_size" || file_size=0
[ "$cursor" -gt "$file_size" ] && cursor=0

diff_rows=""
diff_count=0
diff_total=0
diff_truncated=0
if [ "$cursor" -lt "$file_size" ] && [ -f "$EVENTS_FILE" ]; then
  scan_start=$((cursor + 1))
  unread_bytes=$((file_size - cursor))
  if [ "$unread_bytes" -gt "$MAX_DIFF_BYTES" ]; then
    scan_start=$((file_size - MAX_DIFF_BYTES + 1))
    [ "$scan_start" -lt 1 ] && scan_start=1
    diff_truncated=1
  fi
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    [ "${line:0:1}" = "{" ] || continue
    diff_total=$((diff_total + 1))
    if [ "$diff_count" -ge "$MAX_DIFF_ROWS" ]; then
      continue
    fi
    { read -r d_repo; read -r d_pr; read -r d_type; read -r d_payload; } < <(echo "$line" | jq -r '.repo, .pr, .type, .payload' 2>/dev/null) || continue
    [ -z "$d_repo" ] && continue
    cell=$(infer_stage "$d_payload" "$d_type")
    status="${cell#*|}"
    short_repo="${d_repo##*/}"
    diff_rows+="  ▸ ${short_repo}#${d_pr}: ${status}"$'\n'
    diff_count=$((diff_count + 1))
  done < <(tail -c "+$scan_start" "$EVENTS_FILE")
fi
printf '%s' "$file_size" > "$CURSOR_FILE"

# --- step 4: emit only if there is anything to show ---
if [ "$active_count" -eq 0 ] && [ "$diff_total" -eq 0 ]; then
  exit 0
fi

echo ""
if [ "$active_count" -gt 0 ]; then
  echo "📊 PR watch · ${active_count} active · only \`[human_action_required]\` rows need user intervention"
  printf '%s' "$dashboard_rows"
fi
if [ "$diff_total" -gt 0 ]; then
  echo "▸ since last prompt:"
  printf '%s' "$diff_rows"
  if [ "$diff_total" -gt "$diff_count" ]; then
    echo "  … ${diff_total} 条事件，省略 $((diff_total - diff_count))（详见 ${BDC_HOME:-$HOME/.bdc}/pr-events.jsonl）"
  fi
  if [ "$diff_truncated" -eq 1 ]; then
    echo "  … unread backlog too large; scanned recent ${MAX_DIFF_BYTES} bytes only"
  fi
fi

exit 0
