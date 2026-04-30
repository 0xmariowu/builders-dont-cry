#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
autoloop.sh --plan <plan> [--max-failures <n>] [--allow-run] [--no-mark]
USAGE
}

plan=""
max_failures=1
allow_run=0
mark_complete=1

while [ "$#" -gt 0 ]; do
  case "$1" in
    --plan) plan="$2"; shift 2 ;;
    --max-failures) max_failures="$2"; shift 2 ;;
    --allow-run) allow_run=1; shift ;;
    --no-mark) mark_complete=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'autoloop: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  usage >&2
  exit 3
fi

if ! [[ "$max_failures" =~ ^[0-9]+$ ]] || [ "$max_failures" -lt 1 ]; then
  printf 'autoloop: --max-failures must be a positive integer\n' >&2
  exit 3
fi

"$ROOT/core/scripts/plan-lint.sh" "$plan" >/dev/null
"$ROOT/core/scripts/plan-review.sh" check --plan "$plan" >/dev/null

python3 - "$ROOT" "$plan" "$max_failures" "$allow_run" "$mark_complete" <<'PY'
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

repo_root = Path(sys.argv[1]).resolve()
plan = Path(sys.argv[2]).resolve()
max_failures = int(sys.argv[3])
allow_run = sys.argv[4] == "1"
mark_complete = sys.argv[5] == "1"
text = plan.read_text(encoding="utf-8")

def fail(message: str, code: int = 1) -> None:
    print(f"autoloop: {message}", file=sys.stderr)
    sys.exit(code)

target_match = re.search(r"^> Target root:\s*(.+?)\s*$", text, re.M)
if not target_match:
    target_match = re.search(r"^target_root:\s*(.+?)\s*$", text, re.M)
if not target_match:
    fail("plan missing target root", 3)

target_root = Path(target_match.group(1).strip())
if not target_root.is_absolute():
    target_root = (plan.parent / target_root).resolve()
if not target_root.exists():
    fail(f"target_root does not exist: {target_root}", 3)

def git(args):
    result = subprocess.run(
        ["git", "-C", str(target_root), *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else ""

git_root = git(["rev-parse", "--show-toplevel"])
worktree_root = Path(git_root).resolve() if git_root else target_root
state_dir = worktree_root / ".bdc" / "state"
evidence_dir = worktree_root / ".bdc" / "evidence"
state_dir.mkdir(parents=True, exist_ok=True)
evidence_dir.mkdir(parents=True, exist_ok=True)
events_path = evidence_dir / "autoloop.jsonl"

def now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()

def write_event(record):
    record = {
        "schema_version": 1,
        "ts": now(),
        **record,
    }
    with events_path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, sort_keys=True) + "\n")

def section_after(header: str) -> str:
    start = text.find(header)
    if start == -1:
        return ""
    rest = text[start + len(header):]
    next_header = re.search(r"\n## ", rest)
    return rest[: next_header.start()] if next_header else rest

delivery = section_after("## Delivery Plan") + "\n" + section_after("## Features")
steps = []
for line in delivery.splitlines():
    match = re.search(r"- \[ \]\s+(F\d{3}\.S\d+)\b", line)
    if not match:
        bare = re.search(r"- \[ \]\s+(S\d+):", line)
        if bare:
            feature = "F001"
            steps.append({
                "id": f"{feature}.{bare.group(1)}",
                "line": line,
                "run": (re.search(r"Run:\s*`([^`]+)`", line) or re.search(r"run:\s*`([^`]+)`", line)).group(1) if (re.search(r"Run:\s*`([^`]+)`", line) or re.search(r"run:\s*`([^`]+)`", line)) else "",
                "verify": (re.search(r"(?:Verify:|← verify:)\s*`?([^`—]+)`?", line, re.I).group(1).strip() if re.search(r"(?:Verify:|← verify:)\s*`?([^`—]+)`?", line, re.I) else ""),
            })
            continue
    if not match:
        continue
    step = match.group(1)
    run_match = re.search(r"Run:\s*`([^`]+)`", line)
    verify_match = re.search(r"Verify:\s*`([^`]+)`", line)
    steps.append({
        "id": step,
        "line": line,
        "run": run_match.group(1) if run_match else "",
        "verify": verify_match.group(1) if verify_match else "",
    })

if not steps:
    print("autoloop: no unchecked steps")
    write_event({"type": "complete", "plan": str(plan), "status": "no_unchecked_steps"})
    sys.exit(0)

failures = 0
completed = []

for item in steps:
    step = item["id"]
    write_event({"type": "step_start", "plan": str(plan), "step_id": step})
    if item["run"]:
        if not allow_run:
            write_event({
                "type": "run_blocked",
                "plan": str(plan),
                "step_id": step,
                "command": item["run"],
                "reason": "Run command requires --allow-run",
            })
            fail(f"{step} has Run command; rerun with --allow-run after reviewing it", 2)
        run_result = subprocess.run(
            item["run"],
            cwd=worktree_root,
            shell=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        write_event({
            "type": "run_result",
            "plan": str(plan),
            "step_id": step,
            "command": item["run"],
            "exit_code": run_result.returncode,
            "stdout": run_result.stdout[-2000:],
            "stderr": run_result.stderr[-2000:],
        })
        if run_result.returncode != 0:
            failures += 1
            break

    verify_result = subprocess.run(
        [str(repo_root / "core/scripts/execute.sh"), "--plan", str(plan), "--step", step],
        cwd=worktree_root,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    write_event({
        "type": "verify_result",
        "plan": str(plan),
        "step_id": step,
        "exit_code": verify_result.returncode,
        "stdout": verify_result.stdout[-2000:],
        "stderr": verify_result.stderr[-2000:],
    })
    if verify_result.returncode != 0:
        failures += 1
        break

    completed.append(step)
    if mark_complete:
        updated = plan.read_text(encoding="utf-8")
        updated = re.sub(
            rf"(^- )\[ \](\s+{re.escape(step)}\b)",
            rf"\1[x]\2",
            updated,
            count=1,
            flags=re.M,
        )
        tmp = plan.with_suffix(plan.suffix + ".tmp")
        tmp.write_text(updated, encoding="utf-8")
        os.replace(tmp, plan)
        text = updated

if failures:
    failed_step = steps[len(completed)]["id"]
    write_event({
        "type": "stop",
        "plan": str(plan),
        "step_id": failed_step,
        "reason": "failure_budget_reached" if failures >= max_failures else "step_failed",
        "failures": failures,
        "max_failures": max_failures,
    })
    handoff = subprocess.run(
        [
            str(repo_root / "core/scripts/handoff.sh"),
            "write",
            "--topic",
            f"autoloop-stop-{failed_step}",
            "--root",
            str(worktree_root),
            "--next",
            f"Fix or re-plan {failed_step}; autoloop stopped after verification failure.",
            "--force",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    if handoff.returncode == 0:
        print(handoff.stdout, end="")
    else:
        print(handoff.stderr, end="", file=sys.stderr)
    print(f"autoloop: stopped at {failed_step}")
    sys.exit(1)

write_event({
    "type": "complete",
    "plan": str(plan),
    "completed_steps": completed,
    "status": "ok",
})
print(f"autoloop: completed {len(completed)} step(s)")
print(f"evidence: {events_path}")
PY
