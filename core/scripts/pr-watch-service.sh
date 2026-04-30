#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cmd="${1:-status}"
shift || true

case "$cmd" in
  start)
    exec "$ROOT/core/scripts/watch-pr.sh" ensure-daemon "$@"
    ;;
  stop)
    exec "$ROOT/core/scripts/watch-pr.sh" stop-daemon "$@"
    ;;
  status)
    exec "$ROOT/core/scripts/watch-pr.sh" status "$@"
    ;;
  *)
    printf 'pr-watch-service: usage: pr-watch-service.sh <start|stop|status> ...\n' >&2
    exit 3
    ;;
esac
