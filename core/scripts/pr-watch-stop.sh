#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

cmd="${1:-}"
shift || true

case "$cmd" in
  ignore|unignore)
    exec "$ROOT/core/scripts/watch-pr.sh" "$cmd" "$@"
    ;;
  cleanup)
    root="."
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --root) root="$2"; shift 2 ;;
        *) printf 'pr-watch-stop: unknown arg: %s\n' "$1" >&2; exit 3 ;;
      esac
    done
    find "$root/.bdc/state/pr-watch/ignored" -name '*.json' -mtime +30 -delete 2>/dev/null || true
    printf 'pr-watch-stop: cleanup ok\n'
    ;;
  *)
    printf 'pr-watch-stop: usage: pr-watch-stop.sh <ignore|unignore|cleanup> ...\n' >&2
    exit 3
    ;;
esac
