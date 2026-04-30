#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
execute.sh --plan <plan> --step <F001.S1>
USAGE
}

plan=""
step=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --plan) plan="$2"; shift 2 ;;
    --step) step="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'execute: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$plan" ] || [ -z "$step" ]; then
  usage >&2
  exit 3
fi

"$ROOT/core/scripts/plan-lint.sh" "$plan" >/dev/null
"$ROOT/core/scripts/plan-review.sh" check --plan "$plan" >/dev/null
packet_path="$("$ROOT/core/scripts/step-packet.sh" write --plan "$plan" --step "$step")"
"$ROOT/core/scripts/project-gate-preflight.sh" --packet "$packet_path" >/dev/null
"$ROOT/core/scripts/scope-check.sh" --phase pre --packet "$packet_path" >/dev/null

python3 - "$ROOT" "$plan" "$step" "$packet_path" <<'PY'
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

repo_root = Path(sys.argv[1]).resolve()
plan = Path(sys.argv[2]).resolve()
step = sys.argv[3]
packet_path = Path(sys.argv[4]).resolve()
text = plan.read_text(encoding="utf-8")
packet = json.loads(packet_path.read_text(encoding="utf-8"))
target_root = Path(packet["target_root"]).resolve()

line = ""
bare_step = step.split(".", 1)[1] if "." in step else step
for candidate in text.splitlines():
    if re.search(rf"- \[[ xX]\]\s+{re.escape(step)}\b", candidate) or re.search(rf"- \[[ xX]\]\s+{re.escape(bare_step)}:", candidate):
        line = candidate
        break

if not line:
    print(f"execute: step not found: {step}", file=sys.stderr)
    sys.exit(1)

verify_match = re.search(r"(?:Verify:|← verify:)\s*`?([^`—]+)`?", line, re.I)
if not verify_match:
    print(f"execute: step missing backtick verify command: {step}", file=sys.stderr)
    sys.exit(1)

command = verify_match.group(1).strip()
started = datetime.now(timezone.utc).replace(microsecond=0).isoformat()
result = subprocess.run(
    command,
    cwd=target_root,
    shell=True,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
)
ended = datetime.now(timezone.utc).replace(microsecond=0).isoformat()

head = subprocess.run(
    ["git", "-C", str(target_root), "rev-parse", "--short", "HEAD"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
git_head = head.stdout.strip() if head.returncode == 0 else "no-git"

evidence_dir = target_root / ".bdc" / "evidence"
evidence_dir.mkdir(parents=True, exist_ok=True)
record = {
    "schema_version": 1,
    "step_id": step,
    "command": command,
    "exit_code": result.returncode,
    "timestamp": ended,
    "started_at": started,
    "git_head": git_head,
    "stdout": result.stdout[-2000:],
    "stderr": result.stderr[-2000:],
}
with (evidence_dir / "evidence.jsonl").open("a", encoding="utf-8") as fh:
    fh.write(json.dumps(record, sort_keys=True) + "\n")

print(f"execute: verify command exited {result.returncode}")
print(f"evidence: {evidence_dir / 'evidence.jsonl'}")
if result.stdout:
    print(result.stdout, end="")
if result.stderr:
    print(result.stderr, end="", file=sys.stderr)
if result.returncode != 0:
    sys.exit(result.returncode)

scope = subprocess.run(
    [
        str(repo_root / "core/scripts/scope-check.sh"),
        "--phase",
        "post",
        "--packet",
        str(packet_path),
    ],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
)
if scope.stdout:
    print(scope.stdout, end="")
if scope.stderr:
    print(scope.stderr, end="", file=sys.stderr)
sys.exit(scope.returncode)
PY
