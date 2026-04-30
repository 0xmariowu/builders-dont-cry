#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat <<'USAGE'
dispatcher.sh session-start --root <path> --session <id>
dispatcher.sh session-end --root <path> --session <id>
dispatcher.sh prompt --root <path>
USAGE
}

cmd="${1:-}"
shift || true
root="."
session=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --session) session="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'dispatcher: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

export BDC_HOME="$root/.bdc"

case "$cmd" in
  session-start)
    "$ROOT/core/scripts/session-registry.sh" start --root "$root" --session "$session"
    "$ROOT/runtime/maintenance-orchestrator.sh" --root "$root"
    "$ROOT/core/scripts/startup-resume.sh" --root "$root"
    ;;
  session-end)
    "$ROOT/core/scripts/session-registry.sh" end --root "$root" --session "$session"
    ;;
  prompt)
    "$ROOT/core/scripts/pr-events-flush.sh" --root "$root"
    ;;
  *)
    usage >&2
    exit 3
    ;;
esac
