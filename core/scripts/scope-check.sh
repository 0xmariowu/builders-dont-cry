#!/usr/bin/env bash
# scope-check.sh — Bug 1 真正的修法
#
# Pre/post Codex git snapshot — per-file content hash (NOT path set comparison).
# Catches "step 前 dirty 文件 + Codex 又改它" 这种 path-set-only 漏报场景.
#
# Usage:
#   scope-check.sh --phase pre  --packet <packet.json>
#   scope-check.sh --phase post --packet <packet.json>
#   scope-check.sh --self-test
#
# Phase pre:  snapshot the "at-risk surface" (expected_files ∪ dirty ∪ untracked)
#             with each file's sha256 content hash → state/snap-<wid>-pre/file-hashes.txt
# Phase post: re-snapshot (same set + any new dirty/untracked files) and compare hashes.
#             touched_files = files where pre_hash != post_hash.
#             out_of_scope = touched_files - expected_files.
#             writes evidence JSONL via evidence.sh write --event scope_check.
#
# Strict mode: atomic-plan-core-v1 packets with non-empty expected_files return
# exit 3 when out_of_scope is non-empty. Legacy plans, empty expected_files,
# absent plan_file, and missing plan_file paths remain advisory.

set +e

STATE_DIR="${EXECUTE_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/state}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="${EXECUTE_SCRIPTS_DIR:-$SCRIPT_DIR}"

# ─── Helpers ────────────────────────────────────────────────────

# Compute 12-char sha256 of a file's contents; "absent" if file missing
hash_of_file() {
  local abs="$1"
  if [ -f "$abs" ]; then
    shasum -a 256 "$abs" | cut -d' ' -f1 | cut -c1-12
  else
    echo "absent"
  fi
}

# List the "at-risk surface" relative to target_root:
#   expected_files (from packet) ∪ unstaged dirty ∪ staged dirty ∪ untracked
list_at_risk_files() {
  local target_root="$1"
  local packet="$2"
  {
    jq -r '.expected_files[]?' "$packet" 2>/dev/null
    git -C "$target_root" diff --name-only 2>/dev/null
    git -C "$target_root" diff --cached --name-only 2>/dev/null
    git -C "$target_root" ls-files --others --exclude-standard 2>/dev/null
  } | grep -v '^$' | sort -u
}

plan_schema() {
  local plan_file="$1"
  awk '
    /^## / { exit }
    /^> Plan schema:[[:space:]]/ {
      sub(/^> Plan schema:[[:space:]]+/, "")
      sub(/[[:space:]]+$/, "")
      print
      exit
    }
  ' "$plan_file"
}

strict_scope_enabled() {
  local packet="$1"
  local plan_file expected_count

  plan_file=$(jq -r '.plan_file // ""' "$packet" 2>/dev/null)
  [ -n "$plan_file" ] && [ "$plan_file" != "null" ] || return 1
  [ -f "$plan_file" ] || return 1

  [ "$(plan_schema "$plan_file")" = "atomic-plan-core-v1" ] || return 1

  expected_count=$(jq -r '(.expected_files // []) | length' "$packet" 2>/dev/null)
  [ "${expected_count:-0}" -gt 0 ]
}

# Snapshot a list of files (target-root-relative) into <out_file> as "<rel>\t<hash>" lines
write_hashes() {
  local target_root="$1"
  local files="$2"   # newline-separated list
  local out_file="$3"
  > "$out_file"
  if [ -z "$files" ]; then
    return 0
  fi
  while IFS= read -r rel; do
    [ -z "$rel" ] && continue
    local abs="$target_root/$rel"
    local h
    h=$(hash_of_file "$abs")
    printf '%s\t%s\n' "$rel" "$h" >> "$out_file"
  done <<< "$files"
}

# ─── Phase pre ──────────────────────────────────────────────────

phase_pre() {
  local packet="$1"
  local target_root worktree_id at_risk snap_dir

  target_root=$(jq -r '.target_root' "$packet")
  worktree_id=$(jq -r '.worktree_id' "$packet")
  if [ -z "$target_root" ] || [ "$target_root" = "null" ]; then
    echo "scope-check.sh pre: packet missing target_root" >&2
    return 2
  fi

  snap_dir="$STATE_DIR/snap-${worktree_id}-pre"
  mkdir -p "$snap_dir"

  at_risk=$(list_at_risk_files "$target_root" "$packet")
  write_hashes "$target_root" "$at_risk" "$snap_dir/file-hashes.txt"

  echo "$snap_dir/file-hashes.txt"
}

# ─── Phase post ─────────────────────────────────────────────────

phase_post() {
  local packet="$1"
  local target_root worktree_id

  target_root=$(jq -r '.target_root' "$packet")
  worktree_id=$(jq -r '.worktree_id' "$packet")
  if [ -z "$target_root" ] || [ "$target_root" = "null" ]; then
    echo "scope-check.sh post: packet missing target_root" >&2
    return 2
  fi

  local snap_pre="$STATE_DIR/snap-${worktree_id}-pre"
  local snap_post="$STATE_DIR/snap-${worktree_id}-post"

  if [ ! -f "$snap_pre/file-hashes.txt" ]; then
    echo "scope-check.sh post: pre snapshot missing ($snap_pre/file-hashes.txt). Run --phase pre first." >&2
    return 2
  fi

  mkdir -p "$snap_post"

  # Post at-risk set = pre file list ∪ current at-risk surface
  # (covers Codex creating files that didn't exist at pre)
  local at_risk_post
  at_risk_post=$( {
    cut -f1 "$snap_pre/file-hashes.txt"
    list_at_risk_files "$target_root" "$packet"
  } | grep -v '^$' | sort -u )

  write_hashes "$target_root" "$at_risk_post" "$snap_post/file-hashes.txt"

  # Compute touched_files: files where pre_hash != post_hash.
  # Pre-only: file removed by Codex → pre_hash != "absent".
  # Post-only: file created by Codex → pre_hash treated as "absent".
  local touched_tmp out_of_scope_tmp
  touched_tmp=$(mktemp)
  out_of_scope_tmp=$(mktemp)

  awk -F'\t' '
    FILENAME == ARGV[1] { pre[$1] = $2; next }
    {
      rel = $1; post_hash = $2
      pre_hash = (rel in pre) ? pre[rel] : "absent"
      if (pre_hash != post_hash) print rel
    }
  ' "$snap_pre/file-hashes.txt" "$snap_post/file-hashes.txt" \
    | sort -u > "$touched_tmp"

  # out_of_scope = touched - expected_files
  local expected_tmp
  expected_tmp=$(mktemp)
  jq -r '.expected_files[]?' "$packet" 2>/dev/null | sort -u > "$expected_tmp"

  comm -23 "$touched_tmp" "$expected_tmp" > "$out_of_scope_tmp"

  local mode="advisory"
  if strict_scope_enabled "$packet"; then
    mode="strict"
  fi

  # Write evidence event
  bash "$SCRIPTS_DIR/evidence.sh" write \
    --event scope_check \
    --packet "$packet" \
    --field "touched_files=@$touched_tmp" \
    --field "out_of_scope=@$out_of_scope_tmp" \
    --field mode="$mode"

  # Stdout: out_of_scope file count (for caller convenience)
  local oos_count
  oos_count=$(wc -l < "$out_of_scope_tmp" | tr -d ' ')
  echo "$oos_count"

  rm -f "$touched_tmp" "$out_of_scope_tmp" "$expected_tmp"
  if [ "$mode" = "strict" ] && [ "$oos_count" -gt 0 ]; then
    return 3
  fi
  return 0
}

# ─── Self-test ──────────────────────────────────────────────────

cmd_self_test() {
  local TMP
  TMP=$(mktemp -d)
  export EXECUTE_STATE_DIR="$TMP/state"
  export EXECUTE_EVIDENCE_FILE="$TMP/evidence.jsonl"
  # Make sure evidence.sh is found
  export EXECUTE_SCRIPTS_DIR="$SCRIPTS_DIR"

  # Setup fake target_root (real git repo with some files)
  local FAKE_REPO="$TMP/fake-repo"
  mkdir -p "$FAKE_REPO/auth" "$FAKE_REPO/tests/unit"
  git -C "$FAKE_REPO" init -q
  git -C "$FAKE_REPO" config user.email test@test
  git -C "$FAKE_REPO" config user.name test
  echo "def login(): pass" > "$FAKE_REPO/auth/login.py"
  echo "def middleware(): pass" > "$FAKE_REPO/auth/middleware.py"
  echo "def helper(): pass" > "$FAKE_REPO/auth/helper.py"
  echo "import auth" > "$FAKE_REPO/tests/unit/test_login.py"
  git -C "$FAKE_REPO" add . && git -C "$FAKE_REPO" commit -q -m init

  local WID
  WID=$(printf '%s' "$FAKE_REPO" | shasum -a 256 | cut -c1-12)

  # Helper to make a packet. By default plan_file is deliberately absent on
  # disk, preserving legacy/advisory behavior for older packet fixtures.
  make_packet() {
    local expected_json="$1"
    local plan_file="${2:-test.md}"
    local p="$TMP/packet.json"
    jq -n \
      --arg plan_file "$plan_file" \
      --arg target_root "$FAKE_REPO" \
      --arg worktree_id "$WID" \
      --argjson expected "$expected_json" \
      '{schema_version:1, plan_file:$plan_file, step:"F001.S1", target_root:$target_root, worktree_id:$worktree_id, expected_files:$expected, started_at: now}' \
      > "$p"
    echo "$p"
  }

  make_plan() {
    local schema="$1"
    local plan_file="$TMP/${schema:-legacy}.md"
    cat > "$plan_file" <<EOF
# Scope plan
> Granularity: self-test fixture.
> Target root: $FAKE_REPO
EOF
    if [ -n "$schema" ]; then
      printf '> Plan schema: %s\n' "$schema" >> "$plan_file"
    fi
    cat >> "$plan_file" <<'EOF'

## Goal
self-test
EOF
    echo "$plan_file"
  }

  # ── Case (a): Codex 改 1 个 expected file → out_of_scope 空
  echo "[self-test] Case (a): Codex 改 1 expected file → out_of_scope empty"
  local PACKET
  PACKET=$(make_packet '["auth/login.py"]')
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  # Codex "改了" auth/login.py
  echo "def login(user): return True" > "$FAKE_REPO/auth/login.py"
  local oos
  oos=$(bash "$0" --phase post --packet "$PACKET")
  if [ "$oos" != "0" ]; then
    echo "FAIL: out_of_scope count should be 0, got $oos"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.event == "scope_check" and .out_of_scope == [] and .touched_files == ["auth/login.py"]' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: evidence not as expected"; cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (a) pass"
  # Reset login.py for next case
  git -C "$FAKE_REPO" checkout -- auth/login.py

  # ── Case (b): Codex 改 expected + 1 个 unexpected → out_of_scope 含 unexpected
  echo "[self-test] Case (b): Codex 改 expected + 1 unexpected → out_of_scope contains unexpected"
  PACKET=$(make_packet '["auth/login.py"]')
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  echo "def login(user): return True" > "$FAKE_REPO/auth/login.py"
  echo "def middleware(req): return req" > "$FAKE_REPO/auth/middleware.py"   # NOT in expected
  oos=$(bash "$0" --phase post --packet "$PACKET")
  if [ "$oos" != "1" ]; then
    echo "FAIL: out_of_scope count should be 1, got $oos"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.out_of_scope == ["auth/middleware.py"]' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: out_of_scope should be [auth/middleware.py]"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (b) pass"
  git -C "$FAKE_REPO" checkout -- auth/login.py auth/middleware.py

  # ── Case (c) — KEY CASE: step 前 unexpected 文件已 dirty,Codex 又改它
  # 旧 path-set 方案漏报场景:pre/post path 集合都是 [helper.py] → comm -3 = 空 → 漏报
  # 新 hash 方案:pre_hash != post_hash → detect ✅
  echo "[self-test] Case (c) [KEY]: step 前 unexpected 已 dirty,Codex 再改 → must detect"
  PACKET=$(make_packet '["auth/login.py"]')
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  # Step 前:helper.py 已 dirty(uncommitted edit)
  echo "def helper(x): return x  # WIP" > "$FAKE_REPO/auth/helper.py"
  bash "$0" --phase pre --packet "$PACKET" >/dev/null

  # Codex 改 expected + 又改 dirty 的 helper.py
  echo "def login(user): return True" > "$FAKE_REPO/auth/login.py"
  echo "def helper(x, y): return x + y  # codex changed" > "$FAKE_REPO/auth/helper.py"

  oos=$(bash "$0" --phase post --packet "$PACKET")
  if [ "$oos" != "1" ]; then
    echo "FAIL: out_of_scope count should be 1 (helper.py), got $oos"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.out_of_scope == ["auth/helper.py"]' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: out_of_scope should be [auth/helper.py]"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (c) pass — KEY: dirty file re-touched detected via hash diff"
  git -C "$FAKE_REPO" checkout -- auth/login.py auth/helper.py

  # ── Case (d): step 前 untracked 旧文件,Codex 改它
  echo "[self-test] Case (d): step 前 untracked 旧,Codex 改 → must detect"
  PACKET=$(make_packet '["auth/login.py"]')
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  echo "scratch v1" > "$FAKE_REPO/scratch.txt"   # untracked
  bash "$0" --phase pre --packet "$PACKET" >/dev/null

  echo "def login(user): return True" > "$FAKE_REPO/auth/login.py"
  echo "scratch v2 — codex changed" > "$FAKE_REPO/scratch.txt"  # untracked re-touched

  oos=$(bash "$0" --phase post --packet "$PACKET")
  if [ "$oos" != "1" ]; then
    echo "FAIL: out_of_scope count should be 1 (scratch.txt), got $oos"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.out_of_scope == ["scratch.txt"]' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: out_of_scope should be [scratch.txt]"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (d) pass"
  rm -f "$FAKE_REPO/scratch.txt"
  git -C "$FAKE_REPO" checkout -- auth/login.py

  # ── Case (e): Codex 创建 brand-new file in expected → out_of_scope empty
  echo "[self-test] Case (e): Codex 创建新 expected file → no out_of_scope"
  PACKET=$(make_packet '["auth/login.py", "tests/unit/test_new.py"]')
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  echo "def test_new(): pass" > "$FAKE_REPO/tests/unit/test_new.py"  # new file in expected

  oos=$(bash "$0" --phase post --packet "$PACKET")
  if [ "$oos" != "0" ]; then
    echo "FAIL: out_of_scope count should be 0, got $oos"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.touched_files | contains(["tests/unit/test_new.py"])' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: touched_files should contain tests/unit/test_new.py"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (e) pass"
  rm -f "$FAKE_REPO/tests/unit/test_new.py"

  # ── Case (f): atomic-plan-core-v1 + expected_files + out_of_scope → exit 3
  echo "[self-test] Case (f): atomic-plan-core-v1 out_of_scope → strict exit 3"
  local ATOMIC_PLAN
  ATOMIC_PLAN=$(make_plan "atomic-plan-core-v1")
  PACKET=$(make_packet '["auth/login.py"]' "$ATOMIC_PLAN")
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  echo "def login(user): return True" > "$FAKE_REPO/auth/login.py"
  echo "def middleware(req): return req" > "$FAKE_REPO/auth/middleware.py"
  local strict_out strict_rc
  strict_out=$(bash "$0" --phase post --packet "$PACKET")
  strict_rc=$?
  if [ "$strict_rc" -ne 3 ] || [ "$strict_out" != "1" ]; then
    echo "FAIL: strict out_of_scope should exit 3 with count 1, got rc=$strict_rc out=$strict_out"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.mode == "strict" and .out_of_scope == ["auth/middleware.py"]' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: strict evidence should record mode=strict + middleware out_of_scope"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (f) pass"
  git -C "$FAKE_REPO" checkout -- auth/login.py auth/middleware.py

  # ── Case (g): atomic-plan-core-v1 + expected_files + no out_of_scope → exit 0
  echo "[self-test] Case (g): atomic-plan-core-v1 expected-only change → exit 0"
  PACKET=$(make_packet '["auth/login.py"]' "$ATOMIC_PLAN")
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  echo "def login(user): return True" > "$FAKE_REPO/auth/login.py"
  strict_out=$(bash "$0" --phase post --packet "$PACKET")
  strict_rc=$?
  if [ "$strict_rc" -ne 0 ] || [ "$strict_out" != "0" ]; then
    echo "FAIL: strict expected-only change should exit 0 with count 0, got rc=$strict_rc out=$strict_out"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (g) pass"
  git -C "$FAKE_REPO" checkout -- auth/login.py

  # ── Case (h): atomic-plan-core-v1 + empty expected_files → advisory exit 0
  echo "[self-test] Case (h): atomic-plan-core-v1 empty expected_files stays advisory"
  PACKET=$(make_packet '[]' "$ATOMIC_PLAN")
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  echo "def middleware(req): return req" > "$FAKE_REPO/auth/middleware.py"
  strict_out=$(bash "$0" --phase post --packet "$PACKET")
  strict_rc=$?
  if [ "$strict_rc" -ne 0 ] || [ "$strict_out" != "1" ]; then
    echo "FAIL: empty expected_files should stay advisory rc=0 count=1, got rc=$strict_rc out=$strict_out"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  if ! jq -e '.mode == "advisory"' "$EXECUTE_EVIDENCE_FILE" >/dev/null; then
    echo "FAIL: empty expected_files should record advisory mode"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (h) pass"
  git -C "$FAKE_REPO" checkout -- auth/middleware.py

  # ── Case (i): legacy plan with expected_files → advisory exit 0
  echo "[self-test] Case (i): legacy plan remains advisory"
  local LEGACY_PLAN
  LEGACY_PLAN=$(make_plan "")
  PACKET=$(make_packet '["auth/login.py"]' "$LEGACY_PLAN")
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"

  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  echo "def middleware(req): return req" > "$FAKE_REPO/auth/middleware.py"
  strict_out=$(bash "$0" --phase post --packet "$PACKET")
  strict_rc=$?
  if [ "$strict_rc" -ne 0 ] || [ "$strict_out" != "1" ]; then
    echo "FAIL: legacy plan should stay advisory rc=0 count=1, got rc=$strict_rc out=$strict_out"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (i) pass"
  git -C "$FAKE_REPO" checkout -- auth/middleware.py

  # ── Case (j): absent/missing plan_file paths remain advisory
  echo "[self-test] Case (j): absent and missing plan_file stay advisory"
  PACKET=$(make_packet '["auth/login.py"]')
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"
  bash "$0" --phase pre --packet "$PACKET" >/dev/null
  echo "def middleware(req): return req" > "$FAKE_REPO/auth/middleware.py"
  strict_out=$(bash "$0" --phase post --packet "$PACKET")
  strict_rc=$?
  if [ "$strict_rc" -ne 0 ] || [ "$strict_out" != "1" ]; then
    echo "FAIL: missing plan_file path should stay advisory rc=0 count=1, got rc=$strict_rc out=$strict_out"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  git -C "$FAKE_REPO" checkout -- auth/middleware.py

  local p_no_plan="$TMP/packet-no-plan.json"
  jq 'del(.plan_file)' "$PACKET" > "$p_no_plan"
  > "$EXECUTE_EVIDENCE_FILE"
  rm -rf "$EXECUTE_STATE_DIR"
  bash "$0" --phase pre --packet "$p_no_plan" >/dev/null
  echo "def middleware(req): return req" > "$FAKE_REPO/auth/middleware.py"
  strict_out=$(bash "$0" --phase post --packet "$p_no_plan")
  strict_rc=$?
  if [ "$strict_rc" -ne 0 ] || [ "$strict_out" != "1" ]; then
    echo "FAIL: absent plan_file field should stay advisory rc=0 count=1, got rc=$strict_rc out=$strict_out"
    cat "$EXECUTE_EVIDENCE_FILE"; return 1
  fi
  echo "  ✓ Case (j) pass"
  git -C "$FAKE_REPO" checkout -- auth/middleware.py

  echo "[self-test] all 10 cases passed (incl. advisory + strict scope behavior)"
  rm -rf "$TMP"
  return 0
}

# ─── Entry point ────────────────────────────────────────────────

PHASE=""
PACKET=""

while [ $# -gt 0 ]; do
  case "$1" in
    --phase) PHASE="$2"; shift 2;;
    --packet) PACKET="$2"; shift 2;;
    --self-test|self-test) cmd_self_test; exit $?;;
    *) echo "Usage: $0 --phase pre|post --packet <packet.json>" >&2; exit 2;;
  esac
done

if [ -z "$PHASE" ] || [ -z "$PACKET" ]; then
  echo "Usage:" >&2
  echo "  $0 --phase pre  --packet <packet.json>" >&2
  echo "  $0 --phase post --packet <packet.json>" >&2
  echo "  $0 --self-test" >&2
  exit 2
fi
if [ ! -f "$PACKET" ]; then
  echo "scope-check.sh: packet not found: $PACKET" >&2
  exit 2
fi

case "$PHASE" in
  pre)  phase_pre "$PACKET" ;;
  post) phase_post "$PACKET" ;;
  *) echo "Invalid --phase: $PHASE (expected pre|post)" >&2; exit 2 ;;
esac
