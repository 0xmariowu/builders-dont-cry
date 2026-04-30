#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
pr-watch-auto-detect.sh --root <path> --command <cmd> [--output <text>]
USAGE
}

root="."
command=""
output=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --command) command="$2"; shift 2 ;;
    --output) output="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'pr-watch-auto-detect: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$command" ]; then
  usage >&2
  exit 3
fi

case "$command" in
  *"git push"*|*"gh pr create"*) ;;
  *) exit 0 ;;
esac

if printf '%s\n' "$command" | grep -Eq -- '(^|[[:space:]])(--dry-run|--help|-h)([[:space:]]|$)'; then
  exit 0
fi

python3 - "$ROOT" "$root" "$command" "$output" <<'PY'
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

repo_root = Path(sys.argv[1]).resolve()
root = Path(sys.argv[2]).resolve()
command = sys.argv[3]
output = sys.argv[4]

def event(repo: str, pr: int, event_type: str, payload: str) -> None:
    path = root / ".bdc" / "pr-events.jsonl"
    path.parent.mkdir(parents=True, exist_ok=True)
    record = {
        "schema_version": 1,
        "repo": repo,
        "pr": pr,
        "type": event_type,
        "tag": "watching" if event_type == "registered" else "done",
        "payload": payload,
        "ts": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
    }
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, sort_keys=True) + "\n")

def run(args):
    return subprocess.run(
        args,
        cwd=root,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )

if run(["git", "rev-parse", "--show-toplevel"]).returncode != 0:
    event("unknown", 0, "watch_skip", "not a git worktree")
    sys.exit(0)

repo_result = run(["gh", "repo", "view", "--json", "nameWithOwner", "-q", ".nameWithOwner"])
repo = repo_result.stdout.strip() if repo_result.returncode == 0 else ""
if not repo:
    event("unknown", 0, "watch_skip", "gh repo view unavailable")
    sys.exit(0)

pr = ""
if "gh pr create" in command and output:
    match = re.search(r"https://github\.com/[^/]+/[^/]+/pull/([0-9]+)", output)
    if match:
        pr = match.group(1)

if not pr:
    branch = run(["git", "rev-parse", "--abbrev-ref", "HEAD"]).stdout.strip()
    if branch and branch != "HEAD":
        result = run(["gh", "pr", "list", "--repo", repo, "--head", branch, "--state", "open", "--json", "number", "-q", ".[0].number"])
        pr = result.stdout.strip() if result.returncode == 0 else ""

if not pr or pr == "null":
    event(repo, 0, "watch_skip", "no open PR detected after push/pr-create")
    sys.exit(0)

subprocess.run(
    [str(repo_root / "bin/bdc"), "watch-pr", "register", repo, pr, "--reason", "auto-detected", "--root", str(root)],
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
    text=True,
)
env = os.environ.copy()
env.setdefault("BDC_HOME", str(root / ".bdc"))
env.setdefault("PR_WATCH_STATE_DIR", str(root / ".bdc" / "watch-pr-state"))
env.setdefault("PR_WATCH_DAEMON_LOCK", str(root / ".bdc" / "pr-watch-daemon.lock"))
env.setdefault("PR_WATCH_DAEMON_LOG", str(root / ".bdc" / "pr-watch-daemon.log"))
subprocess.run(
    [str(repo_root / "core/scripts/pr-watch-ensure-daemon.sh")],
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
    text=True,
    env=env,
)
PY
