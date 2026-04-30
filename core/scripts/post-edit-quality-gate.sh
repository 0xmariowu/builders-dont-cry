#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
post-edit-quality-gate.sh --root <path> [--command <cmd>]...
USAGE
}

root="."
commands=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --command) commands+=("$2"); shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'post-edit-quality-gate: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" ${commands[@]+"${commands[@]}"} <<'PY'
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

root = Path(sys.argv[1]).resolve()
commands = list(sys.argv[2:])

def fail(message: str, code: int = 1) -> None:
    print(f"post-edit-quality-gate: {message}", file=sys.stderr)
    sys.exit(code)

if not root.exists():
    fail(f"root does not exist: {root}", 3)

git_root = subprocess.run(
    ["git", "-C", str(root), "rev-parse", "--show-toplevel"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
if git_root.returncode != 0:
    fail(f"root is not a git worktree: {root}", 2)

worktree = Path(git_root.stdout.strip()).resolve()
command_file = worktree / ".bdc" / "post-edit-commands.txt"
if not commands and command_file.exists():
    commands = [
        line.strip()
        for line in command_file.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]

checks = ["git diff --check"]
checks.extend(commands)

evidence_dir = worktree / ".bdc" / "evidence"
evidence_dir.mkdir(parents=True, exist_ok=True)
events = evidence_dir / "post-edit.jsonl"

for command in checks:
    result = subprocess.run(
        command,
        cwd=worktree,
        shell=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    record = {
        "schema_version": 1,
        "checked_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
        "command": command,
        "exit_code": result.returncode,
        "stdout": result.stdout[-2000:],
        "stderr": result.stderr[-2000:],
    }
    with events.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, sort_keys=True) + "\n")
    if result.returncode != 0:
        print(f"post-edit-quality-gate: failed: {command}", file=sys.stderr)
        if result.stdout:
            print(result.stdout, end="")
        if result.stderr:
            print(result.stderr, end="", file=sys.stderr)
        sys.exit(result.returncode)

print(f"post-edit-quality-gate: ok checks={len(checks)}")
PY
