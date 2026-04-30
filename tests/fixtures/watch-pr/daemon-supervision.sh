#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
pid=""
cleanup() {
  [ -n "$pid" ] && kill "$pid" >/dev/null 2>&1 || true
  [ -n "$pid" ] && wait "$pid" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

fake="$tmp/fake-daemon.sh"
cat > "$fake" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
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
mkdir -p "$PR_WATCH_STATE_DIR"
echo "$$" > "$PR_WATCH_DAEMON_LOCK"
file_mtime_epoch "$0" > "$PR_WATCH_STATE_DIR/daemon-version.ts"
sleep 60
SH
chmod +x "$fake"

PR_WATCH_DAEMON_LOCK="$tmp/daemon.lock" \
PR_WATCH_DAEMON_SCRIPT="$fake" \
PR_WATCH_DAEMON_LOG="$tmp/daemon.log" \
PR_WATCH_STATE_DIR="$tmp/.bdc/watch-pr-state" \
BDC_HOME="$tmp/.bdc" \
  "$ROOT/core/scripts/pr-watch-ensure-daemon.sh" >/tmp/bdc-pr-service-start.out

for _ in $(seq 1 50); do
  [ -s "$tmp/daemon.lock" ] && break
  sleep 0.1
done
test -s "$tmp/daemon.lock"
pid="$(cat "$tmp/daemon.lock")"
kill -0 "$pid"

PR_WATCH_DAEMON_LOCK="$tmp/daemon.lock" \
PR_WATCH_DAEMON_SCRIPT="$fake" \
PR_WATCH_DAEMON_LOG="$tmp/daemon.log" \
PR_WATCH_STATE_DIR="$tmp/.bdc/watch-pr-state" \
BDC_HOME="$tmp/.bdc" \
  "$ROOT/core/scripts/pr-watch-ensure-daemon.sh" >/tmp/bdc-pr-service-start2.out
test "$(cat "$tmp/daemon.lock")" = "$pid"

kill "$pid"
wait "$pid" 2>/dev/null || true
pid=""

printf 'pr-daemon-supervision: ok\n'
