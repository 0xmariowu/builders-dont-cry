#!/usr/bin/env bash
# three-strike-detector.sh — break AI's "keep retrying" loop
#
# §1.10 显性失败 落地: connect 3 consecutive runs of the same command
# (same hash, optional same exit_code != 0) → emit advisory: "停下来诊断,
# 不要再 retry, 读 ~/CLAUDE.md § Debugging".  (currently the canonical
# location;wave F will move this content to ${BDC_HOME:-$HOME/.bdc}/standards/debugging.md
# and this pointer should be updated in lockstep with that migration.)
#
# Phase strategy (v8 plan §C.2):
#
#   Phase 1 (current):  log every Bash command + detect 3 consecutive
#     identical commands. exit_code is logged when provided but NOT
#     required for the strike trigger (Hook payload field for exit
#     status is not yet实测; see R11 payload probe).
#
#   Phase 2 (after R11): require exit_code != 0 in all 3 to fire.
#     Toggle via ${BDC_HOME:-$HOME/.bdc}/state/hook-modes/three-strike.mode = "enabled".
#
# Storage: per-worktree JSON, ring-buffer of last N=10 commands.
#   Path: $EXECUTE_STATE_DIR/cmd-history-<worktree_id>.json
#   Schema:
#     [{"hash": "abc...", "cmd": "<truncated>", "exit": -1, "ts": <epoch>}, ...]
#   exit = -1 means "not provided".
#
# Invocation: three-strike-detector.sh <worktree_id> <cmd> [<exit_code>]
# Self-test:  three-strike-detector.sh --self-test
#
# Always exits 0 (advisory, never blocks). Writes warning to stderr.

set +e

STATE_DIR="${EXECUTE_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/state}"
RING_SIZE=10
PHASE_FLAG_FILE="${THREE_STRIKE_PHASE_FILE:-${BDC_HOME:-$HOME/.bdc}/state/hook-modes/three-strike.mode}"

# ─── Phase decision ──────────────────────────────────────────────

# Phase 2 (require exit != 0) iff flag file contents == "enabled".
# Otherwise default to Phase 1 (any 3 consecutive identical commands).
require_failed_exit() {
  [ -f "$PHASE_FLAG_FILE" ] || return 1
  [ "$(tr -d '[:space:]' < "$PHASE_FLAG_FILE")" = "enabled" ]
}

# ─── Main ────────────────────────────────────────────────────────

main() {
  local worktree_id="${1:-}"
  local cmd="${2:-}"
  local exit_code="${3:--1}"

  [ -z "$worktree_id" ] && return 0
  [ -z "$cmd" ] && return 0
  # Bail if jq missing — degrade silently (advisory only)
  command -v jq >/dev/null 2>&1 || return 0

  mkdir -p "$STATE_DIR"
  local hist_file="$STATE_DIR/cmd-history-${worktree_id}.json"

  # Compute short content hash of cmd (12 chars)
  local hash
  hash=$(printf '%s' "$cmd" | shasum -a 256 | cut -c1-12)

  # Truncate cmd for storage (avoid bloating history with 4KB pasted scripts)
  local cmd_short
  cmd_short=$(printf '%s' "$cmd" | head -c 200)

  local now
  now=$(date +%s)

  # Append to ring + keep last RING_SIZE
  local existing="[]"
  [ -f "$hist_file" ] && existing=$(cat "$hist_file" 2>/dev/null || echo "[]")
  # Validate existing is JSON array; reset if corrupt
  echo "$existing" | jq -e 'type == "array"' >/dev/null 2>&1 || existing="[]"

  local new_entry
  new_entry=$(jq -nc \
    --arg hash "$hash" \
    --arg cmd  "$cmd_short" \
    --argjson exit "$exit_code" \
    --argjson ts "$now" \
    '{hash:$hash, cmd:$cmd, exit:$exit, ts:$ts}')

  local updated
  updated=$(echo "$existing" | jq -c --argjson new "$new_entry" --argjson n "$RING_SIZE" \
    '. + [$new] | (if length > $n then .[length-$n:] else . end)')

  printf '%s\n' "$updated" > "$hist_file"

  # Strike detection: are the last 3 entries all the same hash?
  local last_three_hashes
  last_three_hashes=$(echo "$updated" | jq -r '.[-3:] | .[].hash' 2>/dev/null)
  local count
  count=$(echo "$updated" | jq '.[-3:] | length' 2>/dev/null)
  [ "$count" != "3" ] && return 0

  # All three same hash?
  local uniq_count
  uniq_count=$(echo "$last_three_hashes" | sort -u | wc -l | tr -d ' ')
  [ "$uniq_count" != "1" ] && return 0

  # Phase 2: require exit != 0 in all 3
  if require_failed_exit; then
    local all_failed
    all_failed=$(echo "$updated" | jq '[.[-3:] | .[].exit | (. != 0 and . != -1)] | all')
    [ "$all_failed" != "true" ] && return 0
  fi

  # 触发三振警告 (stderr only, never blocks)
  echo "" >&2
  echo "§1.10 三振 (three-strike): the same Bash command has run 3 times in a row." >&2
  echo "  cmd: $cmd_short" >&2
  echo "  ⚠ Stop retrying. Diagnose root cause (read ~/CLAUDE.md § Debugging)." >&2
  echo "" >&2

  return 0
}

# ─── Self-test ───────────────────────────────────────────────────

cmd_self_test() {
  local TMP
  TMP=$(mktemp -d)
  export EXECUTE_STATE_DIR="$TMP/state"
  export THREE_STRIKE_PHASE_FILE="$TMP/hook-mode"
  local pass=0 fail=0

  check() {
    local name="$1"; shift
    if "$@"; then echo "  ✓ $name"; pass=$((pass+1))
    else echo "  ✗ $name"; fail=$((fail+1)); fi
  }

  echo "[self-test] three-strike-detector.sh"

  local WID="abc123def456"
  local HIST="$EXECUTE_STATE_DIR/cmd-history-${WID}.json"

  # ── Case 1: 1 run → no warning, history has 1 entry
  rm -rf "$EXECUTE_STATE_DIR"
  bash "$0" "$WID" "pytest -q" 1 2>"$TMP/err1"
  check "1 run: no warning" test ! -s "$TMP/err1"
  check "1 run: history has 1 entry" \
    bash -c "[ \"\$(jq 'length' '$HIST')\" = 1 ]"

  # ── Case 2: 3 different cmds → no warning
  rm -rf "$EXECUTE_STATE_DIR"
  bash "$0" "$WID" "echo a" 0 2>>"$TMP/err2"
  bash "$0" "$WID" "echo b" 0 2>>"$TMP/err2"
  bash "$0" "$WID" "echo c" 0 2>>"$TMP/err2"
  check "3 different cmds: no strike" test ! -s "$TMP/err2"

  # ── Case 3 (Phase 1): 3 identical cmds → strike warning
  rm -rf "$EXECUTE_STATE_DIR"
  bash "$0" "$WID" "pytest -q" 1 2>"$TMP/err3"
  bash "$0" "$WID" "pytest -q" 1 2>>"$TMP/err3"
  bash "$0" "$WID" "pytest -q" 1 2>>"$TMP/err3"
  check "3 identical (Phase 1): strike fires" grep -q '三振' "$TMP/err3"

  # ── Case 4 (Phase 1): identical cmds with exit=0 still strike (Phase 1
  # doesn't require failure; AI looping on a passing command is also weird)
  rm -rf "$EXECUTE_STATE_DIR"
  for _ in 1 2 3; do
    bash "$0" "$WID" "ls -la" 0 2>>"$TMP/err4"
  done
  check "Phase 1: same cmd 3× (any exit) fires" grep -q '三振' "$TMP/err4"

  # ── Case 5 (Phase 2): identical cmds with exit=0 → no strike
  rm -rf "$EXECUTE_STATE_DIR"
  echo "enabled" > "$THREE_STRIKE_PHASE_FILE"
  for _ in 1 2 3; do
    bash "$0" "$WID" "ls -la" 0 2>>"$TMP/err5"
  done
  check "Phase 2: same cmd 3× exit=0 → no strike (passing!)" \
    test ! -s "$TMP/err5"

  # ── Case 6 (Phase 2): identical cmds with exit=1 → strike
  rm -rf "$EXECUTE_STATE_DIR"
  echo "enabled" > "$THREE_STRIKE_PHASE_FILE"
  for _ in 1 2 3; do
    bash "$0" "$WID" "pytest broken" 1 2>>"$TMP/err6"
  done
  check "Phase 2: same cmd 3× exit≠0 → strike fires" grep -q '三振' "$TMP/err6"

  # ── Case 7: 2 same + 1 different → no strike
  rm -rf "$EXECUTE_STATE_DIR"
  rm -f "$THREE_STRIKE_PHASE_FILE"
  bash "$0" "$WID" "pytest" 1 2>>"$TMP/err7"
  bash "$0" "$WID" "pytest" 1 2>>"$TMP/err7"
  bash "$0" "$WID" "different" 1 2>>"$TMP/err7"
  check "2 same + 1 different: no strike" test ! -s "$TMP/err7"

  # ── Case 8: ring buffer keeps last 10
  rm -rf "$EXECUTE_STATE_DIR"
  for i in $(seq 1 15); do
    bash "$0" "$WID" "cmd-$i" 0 2>/dev/null
  done
  local len
  len=$(jq 'length' "$HIST")
  check "ring buffer caps at 10" test "$len" = "10"

  # ── Case 9: missing args → no-op
  bash "$0" "" "" 2>"$TMP/err9"
  check "empty args → no-op" test ! -s "$TMP/err9"

  # ── Case 10: per-worktree isolation
  rm -rf "$EXECUTE_STATE_DIR"
  bash "$0" "wid-aaa" "samecmd" 1 2>/dev/null
  bash "$0" "wid-aaa" "samecmd" 1 2>/dev/null
  bash "$0" "wid-bbb" "samecmd" 1 2>>"$TMP/err10"
  bash "$0" "wid-aaa" "samecmd" 1 2>>"$TMP/err10"
  check "wid-bbb hist independent of wid-aaa" \
    bash -c "[ \"\$(jq 'length' '$EXECUTE_STATE_DIR/cmd-history-wid-bbb.json')\" = 1 ]"
  check "wid-aaa 3rd run still strikes" grep -q '三振' "$TMP/err10"

  rm -rf "$TMP"
  if [ "$fail" -eq 0 ]; then
    echo "[self-test] all $pass cases passed"
    return 0
  fi
  echo "[self-test] $fail of $((pass+fail)) cases failed"
  return 1
}

case "${1:-}" in
  --self-test|self-test) cmd_self_test ;;
  *) main "$@" ;;
esac
