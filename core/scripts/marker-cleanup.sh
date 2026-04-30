#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
marker-cleanup.sh --root <path>
USAGE
}

root="."
while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'marker-cleanup: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" <<'PY'
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

root = Path(sys.argv[1]).resolve()
git_root = subprocess.run(
    ["git", "-C", str(root), "rev-parse", "--show-toplevel"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
if git_root.returncode != 0:
    print(f"marker-cleanup: root is not a git worktree: {root}", file=sys.stderr)
    sys.exit(2)

worktree = Path(git_root.stdout.strip()).resolve()
head = subprocess.run(
    ["git", "-C", str(worktree), "rev-parse", "HEAD"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
).stdout.strip()

marker_dir = worktree / ".bdc" / "state" / "markers"
removed = []
now = datetime.now(timezone.utc)
if marker_dir.exists():
    for path in sorted(marker_dir.glob("*.json")):
        try:
            record = json.loads(path.read_text(encoding="utf-8"))
            expires_at = datetime.fromisoformat(record.get("expires_at", "1970-01-01T00:00:00+00:00"))
            if expires_at.tzinfo is None:
                expires_at = expires_at.replace(tzinfo=timezone.utc)
        except (ValueError, json.JSONDecodeError):
            expires_at = datetime.fromtimestamp(0, timezone.utc)
            record = {}
        if record.get("head") != head or expires_at < now:
            path.unlink()
            removed.append(path.name)

print(f"marker-cleanup: ok removed={len(removed)}")
PY
