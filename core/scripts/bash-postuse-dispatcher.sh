#!/usr/bin/env bash
# bash-postuse-dispatcher.sh — single PostToolUse-on-Bash entry, fans out to N hooks.
#
# v8 wave C: replaces the previous "PostToolUse on Bash → auto-watch-on-push.sh
# directly" wiring with a dispatcher that also calls log-critical-op.sh and
# three-strike-detector.sh. Each downstream hook is invoked under `set +e` +
# `|| true` so any single failure cannot stop the others (R7 fix — no silent
# no-op). Self-test verifies all three are reached even if one crashes.
#
# Hook protocol: stdin = Claude Code JSON.
# Field locations validated against ${BDC_HOME:-$HOME/.bdc}/scripts/auto-watch-on-push.sh
# and agent-routing-guard.sh:
#   - tool_name        → .tool_name
#   - tool_input.cwd   → .tool_input.cwd  (Bash tool's working-dir arg)
#   - top-level cwd    → .cwd            (session cwd; per Claude Code hooks docs)
#   - command          → .tool_input.command
#   - exit_code        → .tool_response.exit_code (best-effort; fall back to -1)
#
# Defensive: if jq missing, just pipe to the legacy auto-watch hook and exit
# (preserves old behavior — no behavioral regression).
#
# Usage: stdin <JSON>; or  bash-postuse-dispatcher.sh --self-test

set +e

SCRIPTS_DIR="${EXECUTE_SCRIPTS_DIR:-${BDC_HOME:-$HOME/.bdc}/scripts}"

# ─── Main ───────────────────────────────────────────────────────

run_main() {
  local INPUT
  INPUT=$(cat)

  # Defensive: missing jq → pipe to legacy hook only, exit 0
  if ! command -v jq >/dev/null 2>&1; then
    printf '%s' "$INPUT" | bash "$SCRIPTS_DIR/auto-watch-on-push.sh" || true
    return 0
  fi

  local TOOL CMD CWD EXIT_CODE
  TOOL=$(printf '%s' "$INPUT" | jq -r '.tool_name // ""')
  CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // ""')
  # Defense in depth — check both top-level and tool_input (v7 round-3 finding)
  CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // .tool_input.cwd // ""')
  [ -z "$CWD" ] && CWD="$PWD"
  EXIT_CODE=$(printf '%s' "$INPUT" | jq -r '.tool_response.exit_code // -1')

  # Compute worktree_id (canonical real-path, printf '%s' to avoid trailing newline)
  local WT_ROOT WORKTREE_ID
  WT_ROOT=$(git -C "$CWD" rev-parse --show-toplevel 2>/dev/null)
  if [ -n "$WT_ROOT" ]; then
    WORKTREE_ID=$(printf '%s' "$WT_ROOT" | shasum -a 256 | cut -c1-12)
  else
    WORKTREE_ID="no-worktree"
  fi

  # Three independent hooks; each may fail without affecting the others
  bash "$SCRIPTS_DIR/log-critical-op.sh" "$CMD" "$CWD" || true
  bash "$SCRIPTS_DIR/three-strike-detector.sh" "$WORKTREE_ID" "$CMD" "$EXIT_CODE" || true
  printf '%s' "$INPUT" | bash "$SCRIPTS_DIR/auto-watch-on-push.sh" || true

  return 0
}

# ─── Self-test ──────────────────────────────────────────────────

cmd_self_test() {
  local TMP
  TMP=$(mktemp -d)
  local pass=0 fail=0

  check() {
    local name="$1"; shift
    if "$@"; then echo "  ✓ $name"; pass=$((pass+1))
    else echo "  ✗ $name"; fail=$((fail+1)); fi
  }

  echo "[self-test] bash-postuse-dispatcher.sh"

  # Build a fake scripts dir with stubs that record what dispatcher passes them
  local STUBS="$TMP/scripts"
  mkdir -p "$STUBS"

  # Working stubs: log args, exit 0
  cat > "$STUBS/log-critical-op.sh" <<'STUB'
#!/usr/bin/env bash
echo "log-critical-op called: cmd='$1' cwd='$2'" >> "$RECORDER"
exit 0
STUB

  cat > "$STUBS/three-strike-detector.sh" <<'STUB'
#!/usr/bin/env bash
echo "three-strike called: wid='$1' cmd='$2' exit='$3'" >> "$RECORDER"
exit 0
STUB

  cat > "$STUBS/auto-watch-on-push.sh" <<'STUB'
#!/usr/bin/env bash
INPUT=$(cat)
echo "auto-watch called: stdin_bytes=${#INPUT}" >> "$RECORDER"
exit 0
STUB

  chmod +x "$STUBS"/*.sh
  export EXECUTE_SCRIPTS_DIR="$STUBS"
  export RECORDER="$TMP/calls.log"

  # ── Case 1: all three stubs invoked exactly once
  > "$RECORDER"
  local FAKE_REPO="$TMP/repo"
  mkdir -p "$FAKE_REPO" && (cd "$FAKE_REPO" && git init -q)
  local payload
  payload=$(jq -nc \
    --arg tool Bash \
    --arg cmd "echo hello" \
    --arg cwd "$FAKE_REPO" \
    '{tool_name:$tool, tool_input:{command:$cmd, cwd:$cwd}, tool_response:{exit_code:0}, cwd:$cwd}')
  printf '%s' "$payload" | bash "$0"
  check "all 3 stubs invoked" \
    bash -c "[ \"\$(grep -c 'called:' '$RECORDER')\" = 3 ]"
  check "log-critical-op got cmd + cwd" \
    grep -q "log-critical-op called: cmd='echo hello' cwd='$FAKE_REPO'" "$RECORDER"
  check "three-strike got wid + cmd + exit" \
    grep -qE "three-strike called: wid='[a-f0-9]{12}' cmd='echo hello' exit='0'" "$RECORDER"
  check "auto-watch got full stdin" \
    grep -qE "auto-watch called: stdin_bytes=[0-9]+" "$RECORDER"

  # ── Case 2: log-critical-op crashes — others still run
  cat > "$STUBS/log-critical-op.sh" <<'STUB'
#!/usr/bin/env bash
echo "log-critical-op called (crashing)" >> "$RECORDER"
exit 99
STUB
  chmod +x "$STUBS/log-critical-op.sh"
  > "$RECORDER"
  printf '%s' "$payload" | bash "$0"
  check "after crash: log-critical-op still recorded its call" \
    grep -q 'log-critical-op called (crashing)' "$RECORDER"
  check "after crash: three-strike still ran" \
    grep -q 'three-strike called' "$RECORDER"
  check "after crash: auto-watch still ran" \
    grep -q 'auto-watch called' "$RECORDER"

  # Restore working stub
  cat > "$STUBS/log-critical-op.sh" <<'STUB'
#!/usr/bin/env bash
echo "log-critical-op called: cmd='$1' cwd='$2'" >> "$RECORDER"
exit 0
STUB
  chmod +x "$STUBS/log-critical-op.sh"

  # ── Case 3: three-strike crashes — others still run
  cat > "$STUBS/three-strike-detector.sh" <<'STUB'
#!/usr/bin/env bash
echo "three-strike called (crashing)" >> "$RECORDER"
exit 1
STUB
  chmod +x "$STUBS/three-strike-detector.sh"
  > "$RECORDER"
  printf '%s' "$payload" | bash "$0"
  check "three-strike crash: log-critical-op still ran" \
    grep -q 'log-critical-op called' "$RECORDER"
  check "three-strike crash: auto-watch still ran" \
    grep -q 'auto-watch called' "$RECORDER"

  # ── Case 4: missing tool_response.exit_code → fallback to -1
  cat > "$STUBS/three-strike-detector.sh" <<'STUB'
#!/usr/bin/env bash
echo "three-strike called: wid='$1' cmd='$2' exit='$3'" >> "$RECORDER"
exit 0
STUB
  chmod +x "$STUBS/three-strike-detector.sh"
  > "$RECORDER"
  local payload_no_exit
  payload_no_exit=$(jq -nc \
    --arg tool Bash --arg cmd "test" --arg cwd "$FAKE_REPO" \
    '{tool_name:$tool, tool_input:{command:$cmd, cwd:$cwd}, cwd:$cwd}')
  printf '%s' "$payload_no_exit" | bash "$0"
  check "missing exit_code → '-1' fallback" \
    grep -q "exit='-1'" "$RECORDER"

  # ── Case 5: cwd not in a git repo → wid='no-worktree'
  > "$RECORDER"
  local payload_nogit
  payload_nogit=$(jq -nc \
    --arg cmd "echo hi" \
    '{tool_name:"Bash", tool_input:{command:$cmd, cwd:"/tmp"}, tool_response:{exit_code:0}, cwd:"/tmp"}')
  printf '%s' "$payload_nogit" | bash "$0"
  check "non-git cwd → wid='no-worktree'" \
    grep -q "wid='no-worktree'" "$RECORDER"

  # ── Case 6: top-level cwd missing, tool_input.cwd present → still resolves
  > "$RECORDER"
  local payload_topcwd_missing
  payload_topcwd_missing=$(jq -nc \
    --arg cmd "echo" --arg cwd "$FAKE_REPO" \
    '{tool_name:"Bash", tool_input:{command:$cmd, cwd:$cwd}, tool_response:{exit_code:0}}')
  printf '%s' "$payload_topcwd_missing" | bash "$0"
  check "top-level .cwd missing → tool_input.cwd used" \
    bash -c "[ \"\$(grep -c 'called:' '$RECORDER')\" = 3 ]"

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
  *) run_main ;;
esac
