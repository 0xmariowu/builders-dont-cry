#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
approval-marker.sh write --root <path> --kind <name> [--ttl-seconds <n>]
approval-marker.sh check --root <path> --kind <name>
USAGE
}

cmd="${1:-}"
shift || true
root="."
kind=""
ttl=86400

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --kind) kind="$2"; shift 2 ;;
    --ttl-seconds) ttl="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'approval-marker: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$cmd" ] || [ -z "$kind" ]; then
  usage >&2
  exit 3
fi

python3 - "$cmd" "$root" "$kind" "$ttl" <<'PY'
import json
import re
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

cmd, root_arg, kind, ttl_raw = sys.argv[1:5]
ttl = int(ttl_raw)
root = Path(root_arg).resolve()

def fail(message: str, code: int = 1):
    print(f"approval-marker: {message}", file=sys.stderr)
    sys.exit(code)

if not re.match(r"^[a-z0-9_.-]+$", kind):
    fail("kind must be a safe identifier", 3)

git_root = subprocess.run(
    ["git", "-C", str(root), "rev-parse", "--show-toplevel"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
if git_root.returncode != 0:
    fail(f"root is not a git worktree: {root}", 2)

worktree = Path(git_root.stdout.strip()).resolve()
head = subprocess.run(
    ["git", "-C", str(worktree), "rev-parse", "HEAD"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
).stdout.strip()

marker_dir = worktree / ".bdc" / "state" / "markers"
marker_path = marker_dir / f"{kind}.json"
now = datetime.now(timezone.utc).replace(microsecond=0)

if cmd == "write":
    marker_dir.mkdir(parents=True, exist_ok=True)
    record = {
        "schema_version": 1,
        "kind": kind,
        "head": head,
        "created_at": now.isoformat(),
        "expires_at": (now + timedelta(seconds=ttl)).isoformat(),
    }
    marker_path.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(marker_path)
elif cmd == "check":
    if not marker_path.exists():
        fail(f"marker missing: {kind}", 1)
    record = json.loads(marker_path.read_text(encoding="utf-8"))
    if record.get("head") != head:
        fail("marker HEAD does not match current HEAD", 1)
    expires_at = datetime.fromisoformat(record["expires_at"])
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)
    if expires_at < now:
        fail("marker is expired", 1)
    print(f"approval-marker: ok {kind}")
else:
    fail(f"unknown command: {cmd}", 3)
PY
