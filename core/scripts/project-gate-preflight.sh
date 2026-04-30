#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
project-gate-preflight.sh --root <path>
project-gate-preflight.sh --packet <step-packet.json>
USAGE
}

root=""
packet=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --packet) packet="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'project-gate-preflight: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" "$packet" <<'PY'
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

root_arg, packet_arg = sys.argv[1:3]

def fail(message: str, code: int = 1) -> None:
    print(f"project-gate-preflight: {message}", file=sys.stderr)
    sys.exit(code)

if packet_arg:
    packet = Path(packet_arg)
    if not packet.exists():
        fail(f"packet does not exist: {packet}", 3)
    data = json.loads(packet.read_text(encoding="utf-8"))
    root = Path(data["target_root"]).resolve()
elif root_arg:
    root = Path(root_arg).resolve()
else:
    fail("provide --root or --packet", 3)

if not root.exists():
    fail(f"root does not exist: {root}", 3)

def git(args, check=False):
    result = subprocess.run(
        ["git", "-C", str(root), *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    if check and result.returncode != 0:
        fail(result.stderr.strip() or f"git {' '.join(args)} failed", 2)
    return result

toplevel = git(["rev-parse", "--show-toplevel"], check=True).stdout.strip()
worktree = Path(toplevel).resolve()
branch_result = git(["branch", "--show-current"])
branch = branch_result.stdout.strip() or "detached"
head_result = git(["rev-parse", "--short", "HEAD"])
head = head_result.stdout.strip() if head_result.returncode == 0 else "no-head"
status = git(["status", "--porcelain"]).stdout.splitlines()

config_path = worktree / ".bdc" / "config.yaml"
push_policy = "branch-pr"
if config_path.exists():
    for raw in config_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line.startswith("push_policy:"):
            push_policy = line.split(":", 1)[1].strip() or push_policy

warnings = []
if branch in {"main", "master"} and push_policy != "allow-main":
    warnings.append("working on default branch; prefer branch plus PR")
if status:
    warnings.append("worktree has existing changes; keep scope explicit")

state_dir = worktree / ".bdc" / "state"
state_dir.mkdir(parents=True, exist_ok=True)
record = {
    "schema_version": 1,
    "checked_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
    "root": str(worktree),
    "branch": branch,
    "head": head,
    "dirty_count": len(status),
    "push_policy": push_policy,
    "warnings": warnings,
}
out = state_dir / "project-gate.json"
out.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(json.dumps(record, sort_keys=True))
PY
