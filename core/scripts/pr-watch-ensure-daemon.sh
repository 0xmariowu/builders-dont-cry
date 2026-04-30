#!/usr/bin/env bash
# pr-watch-ensure-daemon.sh — start pr-watch-daemon.sh if it is not
# already running. Idempotent. Safe to call from hooks.

set -uo pipefail

LOCK="${PR_WATCH_DAEMON_LOCK:-/tmp/pr-automation-daemon.lock}"
DAEMON="${PR_WATCH_DAEMON_SCRIPT:-$(dirname "$0")/pr-watch-daemon.sh}"
LOG="${PR_WATCH_DAEMON_LOG:-/tmp/pr-watch-daemon.log}"
STATE_DIR="${PR_WATCH_STATE_DIR:-${BDC_HOME:-$HOME/.bdc}/watch-pr-state}"
AUTO_RESTART="${PR_WATCH_AUTO_RESTART:-1}"

resolve_real_path() {
  local path="$1" target depth=0
  while [ -L "$path" ]; do
    depth=$((depth + 1)); [ "$depth" -gt 40 ] && { echo "ensure-daemon: symlink loop" >&2; return 1; }
    target=$(readlink "$path")
    case "$target" in /*) path="$target" ;; *) path="$(dirname "$path")/$target" ;; esac
  done
  local dir base
  dir=$(cd "$(dirname "$path")" 2>/dev/null && pwd) || return 1
  base=$(basename "$path")
  echo "$dir/$base"
}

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

DAEMON_REAL=$(resolve_real_path "$DAEMON" || echo "$DAEMON")

if [ -f "$LOCK" ]; then
  pid=$(cat "$LOCK" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    current_mtime=$(file_mtime_epoch "$DAEMON_REAL")
    running_mtime=""
    [ -f "$STATE_DIR/daemon-version.ts" ] && running_mtime=$(cat "$STATE_DIR/daemon-version.ts" 2>/dev/null || echo "")
    if [ "$AUTO_RESTART" != "0" ] && [ -n "$current_mtime" ] && [ -n "$running_mtime" ] && [ "$running_mtime" != "$current_mtime" ]; then
      echo "ensure-daemon: daemon script changed (was=$running_mtime now=$current_mtime), respawning" >&2
      kill "$pid" 2>/dev/null || true
      sleep 1
      if kill -0 "$pid" 2>/dev/null; then
        kill -9 "$pid" 2>/dev/null || true
      fi
      rm -f "$LOCK"
    else
      exit 0
    fi
  else
    rm -f "$LOCK"
  fi
fi

[ -x "$DAEMON_REAL" ] || { echo "ensure-daemon: $DAEMON_REAL not executable" >&2; exit 0; }

nohup bash "$DAEMON_REAL" >>"$LOG" 2>&1 &
disown 2>/dev/null || true

exit 0
