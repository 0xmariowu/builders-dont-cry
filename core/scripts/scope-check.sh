#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
scope-check.sh --packet <step-packet.json> [--allow <path>]...
USAGE
}

packet=""
allows=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    --packet) packet="$2"; shift 2 ;;
    --allow) allows+=("$2"); shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'scope-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$packet" ]; then
  usage >&2
  exit 3
fi

python3 - "$packet" ${allows[@]+"${allows[@]}"} <<'PY'
import json
import subprocess
import sys
from pathlib import Path

packet = Path(sys.argv[1]).resolve()
allow_args = [Path(item).resolve() for item in sys.argv[2:]]

def fail(message: str, code: int = 1) -> None:
    print(f"scope-check: {message}", file=sys.stderr)
    sys.exit(code)

if not packet.exists():
    fail(f"packet does not exist: {packet}", 3)

data = json.loads(packet.read_text(encoding="utf-8"))
root = Path(data["target_root"]).resolve()
expected = [item.strip().strip("/") for item in data.get("expected_files", []) if item.strip()]

git_root_result = subprocess.run(
    ["git", "-C", str(root), "rev-parse", "--show-toplevel"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
if git_root_result.returncode != 0:
    fail(f"target_root is not a git worktree: {root}", 2)

worktree = Path(git_root_result.stdout.strip()).resolve()
status = subprocess.run(
    ["git", "-C", str(worktree), "status", "--porcelain", "-z", "--untracked-files=all"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    check=False,
)
if status.returncode != 0:
    fail(status.stderr.decode("utf-8", "replace").strip() or "git status failed", 2)

allow_rel = set()
for item in allow_args:
    try:
        rel = item.relative_to(worktree).as_posix()
        allow_rel.add(rel)
    except ValueError:
        pass

def is_allowed(path: str) -> bool:
    if path.startswith(".bdc/") or path == ".bdc":
        return True
    if path in allow_rel:
        return True
    for prefix in expected:
        if path == prefix or path.startswith(prefix.rstrip("/") + "/"):
            return True
        if prefix.startswith(path.rstrip("/") + "/"):
            return True
    return False

raw = status.stdout.decode("utf-8", "replace")
items = [item for item in raw.split("\0") if item]
changed = []
idx = 0
while idx < len(items):
    item = items[idx]
    path = item[3:] if len(item) > 3 else item
    changed.append(path)
    if item.startswith("R") or item.startswith("C"):
        idx += 1
    idx += 1

out_of_scope = sorted(path for path in changed if not is_allowed(path))
if out_of_scope:
    for path in out_of_scope:
        print(f"scope-check: out-of-scope change: {path}", file=sys.stderr)
    sys.exit(1)

print(f"scope-check: ok changed={len(changed)} expected={len(expected)}")
PY
