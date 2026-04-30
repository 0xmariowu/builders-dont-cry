#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
project-goal-check.sh --root <path> --plan <plan>
USAGE
}

root="."
plan=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --plan) plan="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'project-goal-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  usage >&2
  exit 3
fi

python3 - "$root" "$plan" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
plan = Path(sys.argv[2]).resolve()
goal = root / "PROJECT_GOAL.md"

if not goal.exists():
    print("project-goal-check: skipped")
    sys.exit(0)

goal_text = goal.read_text(encoding="utf-8").lower()
plan_text = plan.read_text(encoding="utf-8").lower()

out_of_scope_section = ""
start = goal_text.find("## out of scope")
if start != -1:
    rest = goal_text[start:]
    match = re.search(r"\n## ", rest[len("## out of scope"):])
    out_of_scope_section = rest[: len("## out of scope") + match.start()] if match else rest

conflicts = []
for line in out_of_scope_section.splitlines():
    item = line.strip().lstrip("-* ").strip()
    if len(item) < 4 or item.startswith("##"):
        continue
    if item in plan_text:
        conflicts.append(item)

if conflicts:
    print("project-goal-check: plan conflicts with PROJECT_GOAL.md out-of-scope items", file=sys.stderr)
    for item in conflicts:
        print(f"- {item}", file=sys.stderr)
    sys.exit(1)

print("project-goal-check: ok")
PY
