#!/usr/bin/env bash
# evidence.sh — append a structured event to ${BDC_HOME:-$HOME/.bdc}/evidence/execute.jsonl
#
# Usage:
#   evidence.sh write --event <name> [--packet <packet.json>] [--field key=value]... [--field key=@<file>]
#   evidence.sh --self-test
#
# --packet <file>:  inject step / target_root / worktree_id from packet automatically
# --field key=value: set a string field
# --field key=@<file>: read file content, parse as one-array-element-per-line, set as JSON array
#
# Always appends "ts" (epoch seconds) and "event" automatically.
# Uses jq -n to construct JSON safely (no manual quoting).
# Exit 0 always (evidence write must not block /execute even if jq fails).

set +e

EVIDENCE_FILE="${EXECUTE_EVIDENCE_FILE:-${BDC_HOME:-$HOME/.bdc}/evidence/execute.jsonl}"
mkdir -p "$(dirname "$EVIDENCE_FILE")"

cmd_write() {
  local event=""
  local packet=""
  local -a jq_args=()
  local -a jq_fields=()

  while [ $# -gt 0 ]; do
    case "$1" in
      --event)
        event="$2"; shift 2;;
      --packet)
        packet="$2"; shift 2;;
      --field)
        local kv="$2"; shift 2
        local key="${kv%%=*}"
        local val="${kv#*=}"
        if [ "${val:0:1}" = "@" ]; then
          local file="${val:1}"
          # Read file lines into a JSON array
          local arr_json
          if [ -f "$file" ] && [ -s "$file" ]; then
            arr_json=$(jq -R . "$file" | jq -s . 2>/dev/null)
          else
            arr_json="[]"
          fi
          jq_args+=(--argjson "f_$key" "$arr_json")
          jq_fields+=("$key:\$f_$key")
        else
          jq_args+=(--arg "f_$key" "$val")
          jq_fields+=("$key:\$f_$key")
        fi
        ;;
      *)
        echo "evidence.sh: unknown arg: $1" >&2
        return 2;;
    esac
  done

  if [ -z "$event" ]; then
    echo "evidence.sh: --event required" >&2
    return 2
  fi

  # Inject packet fields if --packet given
  local packet_step="" packet_target_root="" packet_worktree_id=""
  if [ -n "$packet" ] && [ -f "$packet" ]; then
    packet_step=$(jq -r '.step // ""' "$packet" 2>/dev/null)
    packet_target_root=$(jq -r '.target_root // ""' "$packet" 2>/dev/null)
    packet_worktree_id=$(jq -r '.worktree_id // ""' "$packet" 2>/dev/null)
  fi

  # Build the field expression
  local fields_expr=""
  for f in "${jq_fields[@]}"; do
    fields_expr="$fields_expr, $f"
  done

  # -c (compact) is required: evidence is JSONL — one JSON object per line.
  # Without -c, jq pretty-prints over multiple lines and the file becomes
  # un-parseable line-by-line. Caught by end-to-end smoke test 2026-04-27.
  jq -nc \
    --arg event "$event" \
    --arg step "$packet_step" \
    --arg target_root "$packet_target_root" \
    --arg worktree_id "$packet_worktree_id" \
    "${jq_args[@]}" \
    "{event: \$event, ts: now, step: \$step, target_root: \$target_root, worktree_id: \$worktree_id $fields_expr}" \
    >> "$EVIDENCE_FILE" 2>>"$EVIDENCE_FILE.err"

  return 0
}

cmd_self_test() {
  local TMP
  TMP=$(mktemp -d)
  export EXECUTE_EVIDENCE_FILE="$TMP/test-execute.jsonl"

  echo "[self-test] Case 1: simple write event=step_opened"
  bash "$0" write --event step_opened --field step=F001.S1 || { echo "FAIL"; return 1; }
  if ! jq -c . "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: invalid JSONL"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.event == "step_opened" and .step == "F001.S1"' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: fields not as expected"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case 1 pass"

  echo "[self-test] Case 2: array field from file"
  > "$EXECUTE_EVIDENCE_FILE"
  printf 'auth/token.py\nauth/middleware.py\n' > "$TMP/touched.txt"
  bash "$0" write --event scope_check --field "touched_files=@$TMP/touched.txt" || { echo "FAIL"; return 1; }
  if ! jq -e '.touched_files == ["auth/token.py", "auth/middleware.py"]' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: array field not parsed correctly"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case 2 pass"

  echo "[self-test] Case 3: shell-special chars in value"
  > "$EXECUTE_EVIDENCE_FILE"
  bash "$0" write --event verify_finished \
    --field "cmd=pytest -q \"\$WHATEVER\" \`echo bad\`" || { echo "FAIL"; return 1; }
  # The value should be stored verbatim, NOT interpreted by shell
  if ! jq -e '.cmd | contains("$WHATEVER") and contains("`echo bad`")' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: shell special chars not preserved"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case 3 pass"

  echo "[self-test] Case 4: --packet auto-inject step/target_root/worktree_id"
  > "$EXECUTE_EVIDENCE_FILE"
  cat > "$TMP/packet.json" <<EOF
{"schema_version":1,"step":"F002.S3","target_root":"<projects-root>/test","worktree_id":"abcdef123456"}
EOF
  bash "$0" write --event codex_dispatched --packet "$TMP/packet.json" --field model=gpt-5.5 || { echo "FAIL"; return 1; }
  if ! jq -e '.step == "F002.S3" and .target_root == "<projects-root>/test" and .worktree_id == "abcdef123456" and .model == "gpt-5.5"' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: packet auto-inject not working"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case 4 pass"

  echo "[self-test] Case 5: empty array file"
  > "$EXECUTE_EVIDENCE_FILE"
  > "$TMP/empty.txt"
  bash "$0" write --event scope_check --field "touched_files=@$TMP/empty.txt" || { echo "FAIL"; return 1; }
  if ! jq -e '.touched_files == []' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: empty array not handled"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case 5 pass"

  # Caught by 2026-04-27 end-to-end smoke test: jq -n without -c writes
  # pretty-printed JSON (multiple lines per event), violating JSONL format.
  echo "[self-test] Case 6: JSONL format — each event is exactly one line"
  > "$EXECUTE_EVIDENCE_FILE"
  bash "$0" write --event step_opened --field step=F001.S1 --field model=gpt-5.5 || { echo "FAIL"; return 1; }
  bash "$0" write --event scope_check --field "touched_files=@$TMP/empty.txt" || { echo "FAIL"; return 1; }
  bash "$0" write --event verify_finished --field exit_code=0 || { echo "FAIL"; return 1; }
  local lines events
  lines=$(wc -l < "$EXECUTE_EVIDENCE_FILE" | tr -d ' ')
  events=$(grep -c . "$EXECUTE_EVIDENCE_FILE")
  if [ "$lines" != "3" ] || [ "$events" != "3" ]; then
    echo "FAIL: expected 3 events on 3 lines, got $events events on $lines lines"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  # Each line must independently parse as JSON
  if ! jq -c . "$EXECUTE_EVIDENCE_FILE" >/dev/null 2>&1; then
    echo "FAIL: JSONL not parseable line-by-line"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case 6 pass — JSONL format clean"

  echo "[self-test] all 6 cases passed"
  rm -rf "$TMP"
  return 0
}

case "${1:-}" in
  write)
    shift
    cmd_write "$@"
    ;;
  --self-test|self-test)
    cmd_self_test
    ;;
  *)
    echo "Usage: $0 write --event <name> [--packet <file>] [--field key=value]..." >&2
    echo "       $0 --self-test" >&2
    exit 2
    ;;
esac
