#!/usr/bin/env bash
# Clean stale branches + their worktrees at session start.
# Safety rule: never remove dirty or unpushed worktrees silently.

set -u

log() {
  echo "[cleanup] $*"
}

branch_worktree() {
  local branch="$1"
  git worktree list --porcelain 2>/dev/null | awk -v branch_ref="refs/heads/$branch" '
    /^worktree / { sub(/^worktree /, ""); wt=$0 }
    $0 == "branch " branch_ref { print wt; exit }
  '
}

is_dirty_worktree() {
  local wt="$1"
  [ -d "$wt" ] || return 1
  [ -n "$(git -C "$wt" status --porcelain --untracked-files=normal 2>/dev/null)" ]
}

has_unpushed_worktree() {
  local wt="$1" default_branch="$2"
  local upstream ahead_default

  [ -d "$wt" ] || return 1

  upstream=$(git -C "$wt" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)
  if [ -n "$upstream" ]; then
    if [ "$(git -C "$wt" rev-list --count "$upstream"..HEAD 2>/dev/null || echo 0)" -gt 0 ]; then
      return 0
    fi
  fi

  if git -C "$wt" show-ref --verify --quiet "refs/heads/$default_branch"; then
    ahead_default=$(git -C "$wt" rev-list --count "$default_branch"..HEAD 2>/dev/null || echo 0)
    if [ "$ahead_default" -gt 0 ]; then
      return 0
    fi
  fi

  return 1
}

safe_remove_worktree() {
  local wt="$1" default_branch="$2"
  [ -n "$wt" ] || return 0

  if is_dirty_worktree "$wt"; then
    log "skip dirty worktree: $wt"
    return 1
  fi

  if has_unpushed_worktree "$wt" "$default_branch"; then
    log "skip unpushed worktree: $wt"
    return 1
  fi

  git worktree remove "$wt" 2>/dev/null
}

safe_delete_branch() {
  local branch="$1" default_branch="$2"

  if [ "$(git rev-list --count "$default_branch".."$branch" 2>/dev/null || echo 0)" -gt 0 ]; then
    log "skip unpushed branch: $branch"
    return 1
  fi

  git branch -d "$branch" 2>/dev/null
}

detect_default_branch() {
  local default_branch
  default_branch=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|refs/remotes/origin/||')
  [ -z "$default_branch" ] && default_branch=$(git branch -l main master develop 2>/dev/null | head -1 | sed 's/^[* ]*//')
  printf '%s\n' "$default_branch"
}

cmd_self_test() {
  local tmp repo dirty_wt ahead_wt clean_wt
  tmp=$(mktemp -d)
  repo="$tmp/repo"
  mkdir -p "$repo"
  git -C "$repo" init -q -b main
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config user.name Test
  printf 'base\n' > "$repo/file.txt"
  git -C "$repo" add file.txt
  git -C "$repo" commit -q -m base

  git -C "$repo" branch dirty
  dirty_wt="$tmp/dirty-wt"
  git -C "$repo" worktree add -q "$dirty_wt" dirty
  printf 'dirty\n' >> "$dirty_wt/file.txt"
  if (cd "$repo" && safe_remove_worktree "$dirty_wt" main >/tmp/worktree-cleanup-selftest.log 2>&1); then
    echo "[self-test] FAIL: dirty worktree removed"
    rm -rf "$tmp"
    return 1
  fi
  [ -d "$dirty_wt" ] || { echo "[self-test] FAIL: dirty worktree disappeared"; rm -rf "$tmp"; return 1; }

  git -C "$repo" branch ahead
  ahead_wt="$tmp/ahead-wt"
  git -C "$repo" worktree add -q "$ahead_wt" ahead
  printf 'ahead\n' >> "$ahead_wt/file.txt"
  git -C "$ahead_wt" commit -am ahead -q
  if (cd "$repo" && safe_remove_worktree "$ahead_wt" main >/tmp/worktree-cleanup-selftest.log 2>&1); then
    echo "[self-test] FAIL: unpushed worktree removed"
    rm -rf "$tmp"
    return 1
  fi
  [ -d "$ahead_wt" ] || { echo "[self-test] FAIL: unpushed worktree disappeared"; rm -rf "$tmp"; return 1; }

  git -C "$repo" branch clean
  clean_wt="$tmp/clean-wt"
  git -C "$repo" worktree add -q "$clean_wt" clean
  if ! (cd "$repo" && safe_remove_worktree "$clean_wt" main >/tmp/worktree-cleanup-selftest.log 2>&1); then
    echo "[self-test] FAIL: clean worktree not removed"
    rm -rf "$tmp"
    return 1
  fi
  [ ! -d "$clean_wt" ] || { echo "[self-test] FAIL: clean worktree still exists"; rm -rf "$tmp"; return 1; }

  rm -rf "$tmp"
  echo "[self-test] worktree-cleanup.sh passed"
}

main() {
  if [ "${1:-}" = "--self-test" ]; then
    cmd_self_test
    return $?
  fi

  git rev-parse --show-toplevel &>/dev/null || return 0

  local default_branch cleaned branch wt
  default_branch=$(detect_default_branch)
  [ -z "$default_branch" ] && return 0

  git fetch --prune 2>/dev/null || true

  cleaned=0

  for branch in $(git branch --merged "$default_branch" 2>/dev/null | grep -v '^\*' | grep -vw "$default_branch" | sed 's/^ *//'); do
    wt=$(branch_worktree "$branch")
    safe_remove_worktree "$wt" "$default_branch" || continue
    git branch -d "$branch" 2>/dev/null && cleaned=$((cleaned+1)) || true
  done

  for branch in $(git branch -vv 2>/dev/null | grep ': gone]' | awk '{print $1}'); do
    wt=$(branch_worktree "$branch")
    safe_remove_worktree "$wt" "$default_branch" || continue
    safe_delete_branch "$branch" "$default_branch" && cleaned=$((cleaned+1)) || true
  done

  git worktree prune 2>/dev/null || true

  [ "$cleaned" -gt 0 ] && log "Removed $cleaned stale branch(es)"
}

main "$@"
