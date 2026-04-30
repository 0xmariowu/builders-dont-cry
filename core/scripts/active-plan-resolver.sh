#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
active-plan-resolver.sh [--root <path>] [--plans-dir <dir>] [--session-plan <plan>] [--write-current]
USAGE
}

root="."
plans_dir=""
session_plan=""
write_current=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --plans-dir) plans_dir="$2"; shift 2 ;;
    --session-plan) session_plan="$2"; shift 2 ;;
    --write-current) write_current=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'active-plan-resolver: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$ROOT" "$root" "$plans_dir" "$session_plan" "$write_current" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

repo_root = Path(sys.argv[1]).resolve()
root = Path(sys.argv[2]).resolve()
plans_dir_arg = sys.argv[3]
session_plan_arg = sys.argv[4]
write_current = sys.argv[5] == "1"

def fail(message: str, code: int = 1) -> None:
    print(f"active-plan-resolver: {message}", file=sys.stderr)
    sys.exit(code)

if not root.exists():
    fail(f"root does not exist: {root}", 3)

state_dir = root / ".bdc" / "state"
plans_dir = Path(plans_dir_arg).resolve() if plans_dir_arg else root / ".bdc" / "plans"

def check_plan(path: Path) -> bool:
    if not path.exists() or not path.is_file():
        return False
    result = subprocess.run(
        [str(repo_root / "core/scripts/plan-review.sh"), "check", "--plan", str(path)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    return result.returncode == 0

def resolve_candidate(path: str) -> Path:
    candidate = Path(path)
    if not candidate.is_absolute():
        candidate = (root / candidate).resolve()
    return candidate

ordered_candidates = []
if session_plan_arg:
    ordered_candidates.append(resolve_candidate(session_plan_arg))

for marker_name in ["session-plan", "current-plan"]:
    marker = state_dir / marker_name
    if marker.exists():
        raw = marker.read_text(encoding="utf-8").strip()
        if raw:
            ordered_candidates.append(resolve_candidate(raw))

for candidate in ordered_candidates:
    if check_plan(candidate):
        if write_current:
            state_dir.mkdir(parents=True, exist_ok=True)
            (state_dir / "current-plan").write_text(str(candidate) + "\n", encoding="utf-8")
        print(candidate)
        sys.exit(0)

approved = []
if plans_dir.exists():
    for path in sorted(plans_dir.glob("*.md")):
        if check_plan(path):
            approved.append(path.resolve())

if len(approved) == 1:
    if write_current:
        state_dir.mkdir(parents=True, exist_ok=True)
        (state_dir / "current-plan").write_text(str(approved[0]) + "\n", encoding="utf-8")
    print(approved[0])
    sys.exit(0)

if not approved:
    fail(f"no approved plans found in {plans_dir}", 2)

payload = {
    "approved_plans": [str(path) for path in approved],
    "reason": "multiple approved plans; provide --session-plan or write .bdc/state/session-plan",
}
print(json.dumps(payload, indent=2, sort_keys=True), file=sys.stderr)
sys.exit(2)
PY
