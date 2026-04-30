#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
handoff-diff.sh --root <path>
USAGE
}

root="."
while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'handoff-diff: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()

def git(args):
    result = subprocess.run(
        ["git", "-C", str(root), *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else ""

git_root = git(["rev-parse", "--show-toplevel"])
if not git_root:
    print(f"handoff-diff: root is not a git worktree: {root}", file=sys.stderr)
    sys.exit(2)

worktree = Path(git_root).resolve()
anchor_file = worktree / ".git" / "bdc-last-handoff-hash"
anchor = anchor_file.read_text(encoding="utf-8").strip() if anchor_file.exists() else ""
commit_range = f"{anchor}..HEAD" if anchor else ""

record = {
    "schema_version": 1,
    "root": str(worktree),
    "anchor": anchor,
    "commits": git(["log", commit_range, "--pretty=format:%h %s"]).splitlines() if commit_range else [],
    "committed_stat": git(["diff", "--stat", commit_range]).splitlines() if commit_range else [],
    "staged_stat": git(["diff", "--cached", "--stat"]).splitlines(),
    "unstaged_stat": git(["diff", "--stat"]).splitlines(),
    "untracked": [
        line[3:].strip()
        for line in git(["status", "--short"]).splitlines()
        if line.startswith("?? ")
    ],
}
print(json.dumps(record, indent=2, sort_keys=True))
PY
