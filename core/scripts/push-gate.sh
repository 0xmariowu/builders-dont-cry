#!/bin/bash
# push-gate.sh — PreToolUse hook: verify review + branch before push
#
# Checks (in order):
# 1. Not on main/master branch
# 2. Push-approved marker exists
# 3. Marker hash matches current HEAD
# 4. Public/upload sanitize check when repo is public or explicitly marked
#
# Marker is NOT deleted here — it's one-time-use but deletion happens
# via expiry (orchestrator.sh cleans markers >30min old on session start).
# This avoids the problem where pre-push hooks (husky) fail AFTER
# push-gate passes, leaving the user without a marker for retry.
#
# Exit 0 = allow push, Exit 2 = block push.

PUBLIC_SANITIZE_SCRIPT="${PUBLIC_SANITIZE_SCRIPT:-${BDC_HOME:-$HOME/.bdc}/scripts/public-sanitize-check.sh}"

project_dir() {
  if [ -n "${PROJECT_DIR_OVERRIDE:-}" ]; then
    printf '%s\n' "$PROJECT_DIR_OVERRIDE"
    return
  fi
  git rev-parse --show-toplevel 2>/dev/null || pwd
}

repo_visibility() {
  local project_dir="$1"

  if [ -n "${CLAUDE_REPO_VISIBILITY:-}" ]; then
    printf '%s\n' "$CLAUDE_REPO_VISIBILITY" | tr '[:lower:]' '[:upper:]'
    return 0
  fi

  if ! cd "$project_dir" 2>/dev/null; then
    return 1
  fi

  if ! git remote get-url origin >/dev/null 2>&1; then
    return 1
  fi

  if ! command -v gh >/dev/null 2>&1; then
    return 1
  fi

  unset GITHUB_TOKEN
  gh repo view --json visibility -q .visibility 2>/dev/null | tr '[:lower:]' '[:upper:]'
}

should_run_public_sanitize() {
  local project_dir="$1"
  local visibility=""

  if [ "${CLAUDE_PUBLIC_SANITIZE:-}" = "1" ] || [ "${PUBLIC_UPLOAD_SANITIZE:-}" = "1" ]; then
    return 0
  fi

  if [ -f "$project_dir/.claude/public-repo" ] || [ -f "$project_dir/.claude/publish-upload" ]; then
    return 0
  fi

  visibility=$(repo_visibility "$project_dir" || true)
  case "$visibility" in
    PUBLIC)
      return 0
      ;;
    PRIVATE|INTERNAL)
      return 1
      ;;
    "")
      if cd "$project_dir" 2>/dev/null && git remote get-url origin >/dev/null 2>&1; then
        echo "[PUSH GATE] Repo visibility unavailable; skipping public sanitize." >&2
      fi
      return 1
      ;;
    *)
      echo "[PUSH GATE] Unknown repo visibility '$visibility'; skipping public sanitize." >&2
      return 1
      ;;
  esac
}

run_public_sanitize_if_needed() {
  local project_dir="$1"

  should_run_public_sanitize "$project_dir" || return 0

  if [ ! -f "$PUBLIC_SANITIZE_SCRIPT" ]; then
    echo "[PUSH BLOCKED] public sanitize script missing: $PUBLIC_SANITIZE_SCRIPT" >&2
    return 2
  fi

  if ! bash "$PUBLIC_SANITIZE_SCRIPT" --path "$project_dir" >&2; then
    echo "[PUSH BLOCKED] public sanitize failed." >&2
    return 2
  fi
}

main() {
  local project_dir branch marker marker_hash head_hash

  project_dir=$(project_dir)

  # 1. Branch check — never push directly to main/master
  branch=$(cd "$project_dir" && git branch --show-current 2>/dev/null)
  if [ "$branch" = "main" ] || [ "$branch" = "master" ]; then
    echo "[PUSH BLOCKED] Cannot push directly to $branch. Create a feature branch and PR." >&2
    return 2
  fi

  # 2. Review marker check
  marker="$project_dir/.bdc/push-approved"
  if [ ! -f "$marker" ]; then
    echo "[PUSH BLOCKED] Review required before push." >&2
    echo "AI: run /simplify on changed files, then /review-pr. This is the only review checkpoint — do NOT re-run after fixing issues from review. Fix, commit, then re-run /review-pr once." >&2
    return 2
  fi

  # 3. Marker hash must match current HEAD
  marker_hash=$(head -1 "$marker" | cut -d' ' -f2)
  head_hash=$(cd "$project_dir" && git rev-parse --short HEAD 2>/dev/null)
  if [ "$marker_hash" != "$head_hash" ]; then
    rm -f "$marker"
    echo "[PUSH BLOCKED] Marker hash ($marker_hash) != HEAD ($head_hash). Re-run /review-pr." >&2
    return 2
  fi

  # 4. Public/upload sanitize only on public or explicitly marked surfaces
  run_public_sanitize_if_needed "$project_dir" || return 2

  # All checks passed — marker kept for retry if pre-push hook fails.
  # Orchestrator cleans stale markers (>30min) on next session start.
  echo "[PUSH GATE] Review verified. Push approved." >&2
  return 0
}

make_test_repo() {
  local repo="$1"
  mkdir -p "$repo/.claude"
  git -C "$repo" init -q
  git -C "$repo" config user.email test@test
  git -C "$repo" config user.name test
  echo init > "$repo/README.md"
  git -C "$repo" add README.md
  git -C "$repo" commit -q -m init
  git -C "$repo" checkout -q -b feature/test
  local head_hash
  head_hash=$(git -C "$repo" rev-parse --short HEAD)
  printf 'approved %s\n' "$head_hash" > "$repo/.bdc/push-approved"
}

mode_self_test_public_sanitize() {
  local tmp repo stub calls rc
  tmp=$(mktemp -d) || return 1
  trap 'rm -rf "$tmp"' RETURN

  repo="$tmp/repo"
  make_test_repo "$repo"
  calls="$tmp/calls.log"
  stub="$tmp/public-sanitize-stub.sh"
  cat > "$stub" <<'EOF'
#!/bin/bash
echo called >> "$CALL_LOG"
exit "${STUB_RC:-0}"
EOF
  chmod +x "$stub"

  ( export PROJECT_DIR_OVERRIDE="$repo" PUBLIC_SANITIZE_SCRIPT="$stub" CALL_LOG="$calls" CLAUDE_PUBLIC_SANITIZE=1; main )
  rc=$?
  if [ "$rc" -ne 0 ] || [ "$(wc -l < "$calls" 2>/dev/null || echo 0)" -ne 1 ]; then
    echo "FAIL: explicit CLAUDE_PUBLIC_SANITIZE=1 should call sanitizer and pass"
    return 1
  fi

  : > "$calls"
  ( export PROJECT_DIR_OVERRIDE="$repo" PUBLIC_SANITIZE_SCRIPT="$stub" CALL_LOG="$calls" CLAUDE_REPO_VISIBILITY=PRIVATE; main )
  rc=$?
  if [ "$rc" -ne 0 ] || [ -s "$calls" ]; then
    echo "FAIL: private visibility should not call sanitizer"
    return 1
  fi

  : > "$calls"
  ( export PROJECT_DIR_OVERRIDE="$repo" PUBLIC_SANITIZE_SCRIPT="$stub" CALL_LOG="$calls" CLAUDE_REPO_VISIBILITY=PUBLIC; main )
  rc=$?
  if [ "$rc" -ne 0 ] || [ "$(wc -l < "$calls" 2>/dev/null || echo 0)" -ne 1 ]; then
    echo "FAIL: public visibility should call sanitizer"
    return 1
  fi

  : > "$calls"
  ( export PROJECT_DIR_OVERRIDE="$repo" PUBLIC_SANITIZE_SCRIPT="$stub" CALL_LOG="$calls" CLAUDE_PUBLIC_SANITIZE=1 STUB_RC=1; main )
  rc=$?
  if [ "$rc" -ne 2 ] || [ "$(wc -l < "$calls" 2>/dev/null || echo 0)" -ne 1 ]; then
    echo "FAIL: sanitizer failure should block push"
    return 1
  fi

  echo "self-test OK"
}

case "${1:-}" in
  --self-test-public-sanitize)
    mode_self_test_public_sanitize
    exit $?
    ;;
  *)
    main
    exit $?
    ;;
esac
