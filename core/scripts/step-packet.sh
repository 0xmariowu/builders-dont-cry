#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
step-packet.sh write --plan <plan> --step <F001.S1> [--state-dir <dir>]
USAGE
}

cmd="${1:-}"
shift || true

if [ "$cmd" != "write" ]; then
  usage >&2
  exit 3
fi

plan=""
step=""
state_dir=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --plan) plan="$2"; shift 2 ;;
    --step) step="$2"; shift 2 ;;
    --state-dir) state_dir="$2"; shift 2 ;;
    *) printf 'step-packet: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  printf 'step-packet: --plan must point to an existing plan\n' >&2
  exit 3
fi

if ! [[ "$step" =~ ^F[0-9]{3}\.S[0-9]+$ ]]; then
  printf 'step-packet: --step must use combined id format F001.S1\n' >&2
  exit 2
fi

python3 - "$plan" "$step" "$state_dir" <<'PY'
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

plan_file = Path(sys.argv[1]).resolve()
step_id = sys.argv[2]
state_dir_arg = sys.argv[3]
text = plan_file.read_text(encoding="utf-8")

def fail(message: str, code: int = 1) -> None:
    print(f"step-packet: {message}", file=sys.stderr)
    sys.exit(code)

target_match = re.search(r"^target_root:\s*(.+?)\s*$", text, re.M)
if not target_match:
    fail("plan missing target_root", 1)

target_raw = target_match.group(1).strip()
target_root = Path(target_raw)
if not target_root.is_absolute():
    target_root = (plan_file.parent / target_root).resolve()

if not target_root.exists():
    fail(f"target_root does not exist: {target_root}", 1)

git_ok = subprocess.run(
    ["git", "-C", str(target_root), "rev-parse", "--show-toplevel"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
if git_ok.returncode != 0:
    fail(f"target_root is not a git worktree: {target_root}", 2)

worktree_root = Path(git_ok.stdout.strip()).resolve()
worktree_id = hashlib.sha1(str(worktree_root).encode("utf-8")).hexdigest()[:12]

def section_after(header: str) -> str:
    start = text.find(header)
    if start == -1:
        return ""
    rest = text[start + len(header):]
    next_header = re.search(r"\n## ", rest)
    return rest[: next_header.start()] if next_header else rest

def table_value(section: str) -> str:
    for line in section.splitlines():
        cells = [cell.strip().strip("`") for cell in line.strip().strip("|").split("|")]
        if len(cells) >= 2 and cells[0] == step_id:
            return cells[1]
    return ""

features = section_after("## Features")
oracle_section = section_after("## Per-step oracle_source")
stop_section = section_after("## Per-step stop conditions")
delivery = section_after("## Delivery Plan")

expected_raw = table_value(features)
oracle_source = table_value(oracle_section)
stop_condition = table_value(stop_section)

step_line = ""
for line in delivery.splitlines():
    if re.search(rf"- \[[ xX]\]\s+{re.escape(step_id)}\b", line):
        step_line = line.strip()
        break

if not step_line:
    fail(f"{step_id} not found in Delivery Plan", 1)

role_match = re.search(r"Role:\s*([A-Za-z_-]+)", step_line)
role = role_match.group(1) if role_match else ""

if not role:
    fail(f"{step_id} missing Role", 1)

if role in {"coding", "test", "tests"} and not oracle_source:
    fail(f"{step_id} missing oracle_source for coding/test step", 1)

if not stop_condition:
    fail(f"{step_id} missing stop condition", 1)

expected_files = [
    item.strip().strip("`")
    for item in re.split(r",\s*", expected_raw)
    if item.strip()
]

state_dir = Path(state_dir_arg) if state_dir_arg else worktree_root / ".bdc" / "state"
state_dir.mkdir(parents=True, exist_ok=True)

packet = {
    "schema_version": 1,
    "plan_file": str(plan_file),
    "step_id": step_id,
    "target_root": str(worktree_root),
    "worktree_id": worktree_id,
    "expected_files": expected_files,
    "oracle_source": oracle_source,
    "stop_condition": stop_condition,
    "role": role,
    "created_at": datetime.now(timezone.utc).isoformat(),
}

packet_path = state_dir / f"step-{worktree_id}.json"
tmp_path = packet_path.with_suffix(".json.tmp")
tmp_path.write_text(json.dumps(packet, indent=2, sort_keys=True) + "\n", encoding="utf-8")
os.replace(tmp_path, packet_path)
print(packet_path)
PY
