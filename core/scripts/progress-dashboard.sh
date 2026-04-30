#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
progress-dashboard.sh --root <path> [--json]
USAGE
}

root="."
json_out=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --json) json_out=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'progress-dashboard: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" "$json_out" <<'PY'
import json
import re
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
json_out = sys.argv[2] == "1"

def git(args):
    result = subprocess.run(
        ["git", "-C", str(root), *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else ""

git_root = git(["rev-parse", "--show-toplevel"])
worktree = Path(git_root).resolve() if git_root else root
state = worktree / ".bdc" / "state"
evidence = worktree / ".bdc" / "evidence" / "evidence.jsonl"
current_plan_marker = state / "current-plan"
current_plan = current_plan_marker.read_text(encoding="utf-8").strip() if current_plan_marker.exists() else ""

steps_total = 0
steps_done = 0
next_step = ""
if current_plan and Path(current_plan).exists():
    text = Path(current_plan).read_text(encoding="utf-8")
    current_feature = "F001"
    for line in text.splitlines():
        feature_match = re.search(r"^###\s+(F\d{3}):", line)
        if feature_match:
            current_feature = feature_match.group(1)
        match = re.search(r"- \[([ xX])\]\s+(F\d{3}\.S\d+)\b", line)
        bare_match = None if match else re.search(r"- \[([ xX])\]\s+(S\d+):", line)
        if bare_match:
            match = bare_match
            step_id = f"{current_feature}.{bare_match.group(2)}"
        else:
            step_id = match.group(2) if match else ""
        if not match:
            continue
        steps_total += 1
        if match.group(1).lower() == "x":
            steps_done += 1
        elif not next_step:
            next_step = step_id

latest_evidence = None
if evidence.exists():
    for raw in evidence.read_text(encoding="utf-8").splitlines():
        if raw.strip():
            try:
                latest_evidence = json.loads(raw)
            except json.JSONDecodeError:
                latest_evidence = {"error": "invalid evidence record"}

doctor_warnings = []
if not current_plan:
    doctor_warnings.append("no current plan marker")
if latest_evidence and latest_evidence.get("exit_code") not in {0, None}:
    doctor_warnings.append("latest evidence failed")

record = {
    "schema_version": 1,
    "root": str(worktree),
    "branch": git(["branch", "--show-current"]) or "detached",
    "head": git(["rev-parse", "--short", "HEAD"]) or "no-git",
    "active_plan": current_plan,
    "steps_total": steps_total,
    "steps_done": steps_done,
    "current_step": next_step,
    "evidence_status": "present" if latest_evidence else "missing",
    "latest_evidence": latest_evidence,
    "doctor_warnings": doctor_warnings,
}

if json_out:
    print(json.dumps(record, indent=2, sort_keys=True))
else:
    print("BDC progress")
    print(f"root: {record['root']}")
    print(f"plan: {record['active_plan'] or '<none>'}")
    print(f"step: {record['current_step'] or '<none>'}")
    print(f"evidence: {record['evidence_status']}")
    for warning in doctor_warnings:
        print(f"warning: {warning}")
PY
