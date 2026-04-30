#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
push-gate.sh --root <path> [--kind <marker-kind>]
USAGE
}

root="."
kind="publish"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --kind) kind="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'push-gate: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" <<'PY'
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()

def fail(message: str, code: int = 1) -> None:
    print(f"push-gate: {message}", file=sys.stderr)
    sys.exit(code)

result = subprocess.run(
    ["git", "-C", str(root), "rev-parse", "--show-toplevel"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
if result.returncode != 0:
    fail(f"root is not a git worktree: {root}", 2)

worktree = Path(result.stdout.strip()).resolve()
branch = subprocess.run(
    ["git", "-C", str(worktree), "branch", "--show-current"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
).stdout.strip()

if branch in {"main", "master"}:
    fail(f"direct push from {branch} is blocked; use a branch plus PR", 1)
PY

"$ROOT/core/scripts/project-gate-preflight.sh" --root "$root" >/dev/null
"$ROOT/core/scripts/approval-marker.sh" check --root "$root" --kind "$kind" >/dev/null

if [ "${BDC_PUBLIC_SANITIZE:-0}" = "1" ] || [ -e "$root/.bdc/public-repo" ] || [ -e "$root/.bdc/publish-upload" ]; then
  "$ROOT/runtime/release-check.sh" "$root" >/dev/null
fi

printf 'push-gate: ok\n'
