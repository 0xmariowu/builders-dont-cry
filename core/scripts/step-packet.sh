#!/usr/bin/env bash
# step-packet.sh — write/read/clean a step packet for /execute + scope-check
#
# Usage:
#   step-packet.sh write  --plan <plan.md> --step <F001.S1>   # writes ${BDC_HOME:-$HOME/.bdc}/state/step-<wid>.json, prints path
#   step-packet.sh read   --plan <plan.md>                     # prints target_root from plan
#   step-packet.sh clean  --plan <plan.md>                     # removes state file for this plan's worktree
#   step-packet.sh --self-test
#
# Plan schema requirements (per /plan SKILL.md, v8 Bug 3):
#   - Plan must contain `> Target root: <abs path>` near the top
#   - Per-step expected_files table is optional but recommended:
#       ## Per-step expected_files
#       | Step | Files (target-root-relative, JSON array) |
#       |------|-------|
#       | F001.S1 | `["auth/login.py", "tests/unit/test_login.py"]` |
#   - Per-step oracle_source table is required for coding steps and TDD RED assertions:
#       ## Per-step oracle_source
#       | Step | oracle_source |
#       |------|---------------|
#       | F001.S1 | `bug report 2026-04-28: bare S1 must be rejected` |
#   - Per-step stop conditions table is optional at packet time; plan-lint
#     hard-gates required rows for atomic-plan-core-v1 coding steps:
#       ## Per-step stop conditions
#       | Step | Stop if |
#       |------|---------|
#       | F001.S1 | `verify shows contract mismatch` |
#
# Exit codes:
#   0 — success
#   2 — plan file invalid / missing Target root
#   3 — target_root not a git repo
#   4 — coding step missing oracle_source

set +e

STATE_DIR="${EXECUTE_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/state}"

# ─── Helpers ────────────────────────────────────────────────────

extract_target_root() {
  local plan_file="$1"
  # v8 P0#1: only scan plan-top region (above first '## ' heading) — example
  # rows inside ## sections must NOT be picked up. This pins the field
  # to a single, file-top, authoritative location per /plan SKILL.md.
  awk '
    /^## / { exit }
    /^> Target root:[[:space:]]/ {
      sub(/^> Target root:[[:space:]]+/, "")
      sub(/[[:space:]]+$/, "")
      print
      exit
    }
  ' "$plan_file"
}

worktree_id_for() {
  local path="$1"
  # printf '%s' must NOT add newline (R6 修订: bash echo 带换行会让两端 hash 不同)
  printf '%s' "$path" | shasum -a 256 | cut -c1-12
}

# Extract expected_files JSON array for a step from the "Per-step expected_files" table.
# Echoes "[]" if step row missing or section absent.
extract_expected_files() {
  local plan_file="$1"
  local step="$2"
  # Section between `## Per-step expected_files` and the next `## ` heading.
  # Within that section, find a row starting with `| <step> ` (allow leading spaces),
  # then pull the JSON array from the first backtick-delimited cell.
  local row
  row=$(awk -v marker='^## Per-step expected_files' '
    $0 ~ marker { in_section=1; next }
    /^## / && in_section { in_section=0 }
    in_section { print }
  ' "$plan_file" | grep -E "^\| *${step//./\\.} " | head -1)

  if [ -z "$row" ]; then
    echo "[]"
    return
  fi

  # Pull the first backtick-quoted JSON content
  local arr
  arr=$(echo "$row" | sed -nE 's/.*`(\[[^`]*\])`.*/\1/p')
  if [ -z "$arr" ]; then
    echo "[]"
    return
  fi
  # Validate it's actually JSON array; fallback to [] if not parseable
  if ! echo "$arr" | jq -e 'type == "array"' >/dev/null 2>&1; then
    echo "[]"
    return
  fi
  echo "$arr"
}

# Extract oracle_source string for a step from the "Per-step oracle_source" table.
# Echoes "" if the row or section is absent.
extract_oracle_source() {
  local plan_file="$1"
  local step="$2"
  local row
  row=$(awk -v marker='^## Per-step oracle_source' '
    $0 ~ marker { in_section=1; next }
    /^## / && in_section { in_section=0 }
    in_section { print }
  ' "$plan_file" | grep -E "^\| *${step//./\\.} " | head -1)

  if [ -z "$row" ]; then
    echo ""
    return
  fi

  local value
  value=$(echo "$row" | sed -nE 's/.*`([^`]*)`.*/\1/p')
  if [ -z "$value" ]; then
    echo ""
    return
  fi
  echo "$value"
}

# Extract stop_condition string for a step from the "Per-step stop conditions" table.
# Echoes "" if the row or section is absent.
extract_stop_condition() {
  local plan_file="$1"
  local step="$2"
  local row
  row=$(awk -v marker='^## Per-step stop conditions' '
    $0 ~ marker { in_section=1; next }
    /^## / && in_section { in_section=0 }
    in_section { print }
  ' "$plan_file" | grep -E "^\| *${step//./\\.} " | head -1)

  if [ -z "$row" ]; then
    echo ""
    return
  fi

  local value
  value=$(echo "$row" | sed -nE 's/.*`([^`]*)`.*/\1/p')
  if [ -z "$value" ]; then
    echo ""
    return
  fi
  echo "$value"
}

extract_step_role() {
  local plan_file="$1"
  local step="$2"
  local feature="${step%%.*}"
  local step_id="${step#*.}"

  awk -v feature="$feature" -v step_id="$step_id" '
    /^### F[0-9][0-9][0-9]:/ {
      in_feature = ($0 ~ "^### " feature ":")
      next
    }
    in_feature {
      if (index($0, "- [ ] " step_id ":") == 1 || index($0, "- [x] " step_id ":") == 1) {
        role=$0
        sub(/^.*— /, "", role)
        sub(/[[:space:]]+$/, "", role)
        print role
        exit
      }
    }
  ' "$plan_file"
}

# ─── Commands ───────────────────────────────────────────────────

cmd_write() {
  local plan_file="" step=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --plan) plan_file="$2"; shift 2;;
      --step) step="$2"; shift 2;;
      --state-dir) STATE_DIR="$2"; shift 2;;
      *) echo "step-packet.sh write: unknown arg: $1" >&2; return 2;;
    esac
  done

  if [ -z "$plan_file" ] || [ ! -f "$plan_file" ]; then
    echo "step-packet.sh write: --plan must point to existing file" >&2
    return 2
  fi
  if [ -z "$step" ]; then
    echo "step-packet.sh write: --step required (e.g. F001.S2)" >&2
    return 2
  fi
  if ! [[ "$step" =~ ^F[0-9]{3}\.S[0-9]+$ ]]; then
    echo "step-packet.sh write: --step must use combined id format F001.S1, got: $step" >&2
    return 2
  fi

  local target_root
  target_root=$(extract_target_root "$plan_file")
  if [ -z "$target_root" ]; then
    echo "step-packet.sh write: plan missing '> Target root: <abs path>' line" >&2
    echo "  See /plan SKILL.md (v8 Bug 3) for plan schema" >&2
    return 2
  fi

  if ! git -C "$target_root" rev-parse --show-toplevel >/dev/null 2>&1; then
    echo "step-packet.sh write: target_root not a git repo: $target_root" >&2
    return 3
  fi

  local worktree_id
  worktree_id=$(worktree_id_for "$target_root")

  local expected_files oracle_source stop_condition role
  expected_files=$(extract_expected_files "$plan_file" "$step")
  oracle_source=$(extract_oracle_source "$plan_file" "$step")
  stop_condition=$(extract_stop_condition "$plan_file" "$step")
  role=$(extract_step_role "$plan_file" "$step")

  if [ "$role" = "coding" ] && [ -z "$oracle_source" ]; then
    echo "step-packet.sh write: coding step $step missing oracle_source" >&2
    echo "  Add a row under '## Per-step oracle_source' with an external source for expected behavior." >&2
    return 4
  fi

  mkdir -p "$STATE_DIR"
  local packet="$STATE_DIR/step-${worktree_id}.json"

  jq -n \
    --arg plan_file "$plan_file" \
    --arg step "$step" \
    --arg target_root "$target_root" \
    --arg worktree_id "$worktree_id" \
    --arg role "$role" \
    --arg oracle_source "$oracle_source" \
    --arg stop_condition "$stop_condition" \
    --argjson expected_files "$expected_files" \
    '{schema_version: 1, plan_file: $plan_file, step: $step, step_id: $step, role: $role, target_root: $target_root, worktree_id: $worktree_id, expected_files: $expected_files, oracle_source: $oracle_source, stop_condition: $stop_condition, started_at: now}' \
    > "$packet"

  echo "$packet"
  return 0
}

cmd_read() {
  local plan_file=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --plan) plan_file="$2"; shift 2;;
      *) echo "step-packet.sh read: unknown arg: $1" >&2; return 2;;
    esac
  done

  if [ -z "$plan_file" ] || [ ! -f "$plan_file" ]; then
    echo "step-packet.sh read: --plan must point to existing file" >&2
    return 2
  fi

  local target_root
  target_root=$(extract_target_root "$plan_file")
  if [ -z "$target_root" ]; then
    echo "step-packet.sh read: plan missing '> Target root:' line" >&2
    return 2
  fi
  echo "$target_root"
}

cmd_clean() {
  local plan_file=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --plan) plan_file="$2"; shift 2;;
      *) echo "step-packet.sh clean: unknown arg: $1" >&2; return 2;;
    esac
  done

  if [ -z "$plan_file" ] || [ ! -f "$plan_file" ]; then
    echo "step-packet.sh clean: --plan must point to existing file" >&2
    return 2
  fi

  local target_root
  target_root=$(extract_target_root "$plan_file")
  [ -z "$target_root" ] && return 0  # nothing to clean

  local worktree_id
  worktree_id=$(worktree_id_for "$target_root")
  rm -f "$STATE_DIR/step-${worktree_id}.json"
}

# ─── Self-test ──────────────────────────────────────────────────

cmd_self_test() {
  local TMP
  TMP=$(mktemp -d)
  export EXECUTE_STATE_DIR="$TMP/state"

  # Setup: a fake target_root (real git repo)
  local FAKE_REPO="$TMP/fake-repo"
  mkdir -p "$FAKE_REPO"
  git -C "$FAKE_REPO" init -q
  git -C "$FAKE_REPO" config user.email test@test
  git -C "$FAKE_REPO" config user.name test
  echo "init" > "$FAKE_REPO/README"
  git -C "$FAKE_REPO" add . && git -C "$FAKE_REPO" commit -q -m init

  echo "[self-test] Case (a): plan with Target root + full step table → packet written"
  cat > "$TMP/plan-good.md" <<EOF
# Test plan
> Granularity: ...
> Target root: $FAKE_REPO

## Goal
test

## Per-step expected_files
| Step | Files (target-root-relative, JSON array) |
|------|-------|
| F001.S1 | \`["auth/login.py", "tests/unit/test_login.py"]\` |
| F001.S2 | \`["auth/middleware.py"]\` |

## Per-step oracle_source
| Step | oracle_source |
|------|---------------|
| F001.S1 | \`bug report: login regression must stay covered\` |

## Per-step stop conditions
| Step | Stop if |
|------|---------|
| F001.S1 | \`verify shows login contract mismatch\` |

## Features
### F001: foo — todo
- [ ] S1: do thing ← verify: pytest -q — coding
EOF

  local packet_path
  packet_path=$(bash "$0" write --plan "$TMP/plan-good.md" --step F001.S1)
  if [ ! -f "$packet_path" ]; then
    echo "FAIL: packet not written"; return 1
  fi
  if ! jq -e '.schema_version == 1' "$packet_path" >/dev/null; then
    echo "FAIL: schema_version missing"; cat "$packet_path"; return 1
  fi
  if ! jq -e --arg root "$FAKE_REPO" '.target_root == $root' "$packet_path" >/dev/null; then
    echo "FAIL: target_root mismatch"; cat "$packet_path"; return 1
  fi
  if ! jq -e '.worktree_id | length == 12' "$packet_path" >/dev/null; then
    echo "FAIL: worktree_id should be 12 chars"; cat "$packet_path"; return 1
  fi
  if ! jq -e '.expected_files == ["auth/login.py", "tests/unit/test_login.py"]' "$packet_path" >/dev/null; then
    echo "FAIL: expected_files mismatch"; cat "$packet_path"; return 1
  fi
  if ! jq -e '.oracle_source == "bug report: login regression must stay covered"' "$packet_path" >/dev/null; then
    echo "FAIL: oracle_source mismatch"; cat "$packet_path"; return 1
  fi
  if ! jq -e '.stop_condition == "verify shows login contract mismatch"' "$packet_path" >/dev/null; then
    echo "FAIL: stop_condition mismatch"; cat "$packet_path"; return 1
  fi
  echo "  ✓ Case (a) pass"

  echo "[self-test] Case (b): bare S1 step id → exit 2"
  bash "$0" write --plan "$TMP/plan-good.md" --step S1 2>/dev/null
  if [ $? -ne 2 ]; then
    echo "FAIL: bare step id should exit 2"; return 1
  fi
  echo "  ✓ Case (b) pass"

  echo "[self-test] Case (c): plan missing Target root → exit 2"
  cat > "$TMP/plan-no-root.md" <<EOF
# Test plan
## Goal
nothing
EOF
  bash "$0" write --plan "$TMP/plan-no-root.md" --step F001.S1 2>/dev/null
  if [ $? -ne 2 ]; then
    echo "FAIL: should exit 2 when Target root missing"; return 1
  fi
  echo "  ✓ Case (c) pass"

  echo "[self-test] Case (d): target_root not a git repo → exit 3"
  cat > "$TMP/plan-bad-root.md" <<EOF
# Test plan
> Target root: $TMP/not-a-repo
## Goal
test
EOF
  bash "$0" write --plan "$TMP/plan-bad-root.md" --step F001.S1 2>/dev/null
  if [ $? -ne 3 ]; then
    echo "FAIL: should exit 3 when target_root not a git repo"; return 1
  fi
  echo "  ✓ Case (d) pass"

  echo "[self-test] Case (e): plan with Target root but no Per-step table → expected_files = []"
  cat > "$TMP/plan-no-table.md" <<EOF
# Test plan
> Target root: $FAKE_REPO

## Goal
test
EOF
  packet_path=$(bash "$0" write --plan "$TMP/plan-no-table.md" --step F001.S1)
  if ! jq -e '.expected_files == []' "$packet_path" >/dev/null; then
    echo "FAIL: expected_files should be []"; cat "$packet_path"; return 1
  fi
  if ! jq -e '.oracle_source == ""' "$packet_path" >/dev/null; then
    echo "FAIL: oracle_source should default to empty string"; cat "$packet_path"; return 1
  fi
  if ! jq -e '.stop_condition == ""' "$packet_path" >/dev/null; then
    echo "FAIL: stop_condition should default to empty string"; cat "$packet_path"; return 1
  fi
  echo "  ✓ Case (e) pass"

  echo "[self-test] Case (f): read command outputs target_root"
  local got
  got=$(bash "$0" read --plan "$TMP/plan-good.md")
  if [ "$got" != "$FAKE_REPO" ]; then
    echo "FAIL: read output: $got, expected: $FAKE_REPO"; return 1
  fi
  echo "  ✓ Case (f) pass"

  echo "[self-test] Case (g): clean command removes state file"
  bash "$0" write --plan "$TMP/plan-good.md" --step F001.S1 >/dev/null
  local wid
  wid=$(printf '%s' "$FAKE_REPO" | shasum -a 256 | cut -c1-12)
  if [ ! -f "$EXECUTE_STATE_DIR/step-${wid}.json" ]; then
    echo "FAIL: setup — state file should exist before clean"; return 1
  fi
  bash "$0" clean --plan "$TMP/plan-good.md"
  if [ -f "$EXECUTE_STATE_DIR/step-${wid}.json" ]; then
    echo "FAIL: state file still exists after clean"; return 1
  fi
  echo "  ✓ Case (g) pass"

  echo "[self-test] Case (h): coding step without oracle_source → exit 4"
  cat > "$TMP/plan-coding-no-oracle.md" <<EOF
# Test plan
> Target root: $FAKE_REPO

## Goal
test

## Features
### F001: foo — todo
- [ ] S1: write test ← verify: true — coding
EOF
  bash "$0" write --plan "$TMP/plan-coding-no-oracle.md" --step F001.S1 2>/dev/null
  if [ $? -ne 4 ]; then
    echo "FAIL: coding step without oracle_source should exit 4"; return 1
  fi
  echo "  ✓ Case (h) pass"

  echo "[self-test] Case (i): docs step without oracle_source → packet written"
  cat > "$TMP/plan-docs-no-oracle.md" <<EOF
# Test plan
> Target root: $FAKE_REPO

## Goal
test

## Features
### F001: foo — todo
- [ ] S1: update docs ← verify: true — docs
EOF
  packet_path=$(bash "$0" write --plan "$TMP/plan-docs-no-oracle.md" --step F001.S1)
  if [ ! -f "$packet_path" ]; then
    echo "FAIL: docs packet not written"; return 1
  fi
  if ! jq -e '.oracle_source == ""' "$packet_path" >/dev/null; then
    echo "FAIL: docs oracle_source should stay empty"; cat "$packet_path"; return 1
  fi
  echo "  ✓ Case (i) pass"

  echo "[self-test] all 9 cases passed"
  rm -rf "$TMP"
  return 0
}

# ─── Entry point ────────────────────────────────────────────────

case "${1:-}" in
  write) shift; cmd_write "$@" ;;
  read)  shift; cmd_read "$@" ;;
  clean) shift; cmd_clean "$@" ;;
  --self-test|self-test) cmd_self_test ;;
  *)
    echo "Usage:" >&2
    echo "  $0 write --plan <plan.md> --step <step_id>" >&2
    echo "  $0 read --plan <plan.md>" >&2
    echo "  $0 clean --plan <plan.md>" >&2
    echo "  $0 --self-test" >&2
    exit 2
    ;;
esac
