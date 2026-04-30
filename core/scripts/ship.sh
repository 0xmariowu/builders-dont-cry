#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
ship.sh [--root <path>] [--verdict <path>]
USAGE
}

root="."
verdict_path=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --verdict) verdict_path="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'ship: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" "$verdict_path" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
verdict_arg = sys.argv[2]

def fail(message: str, code: int = 1) -> None:
    print(f"NO-GO: {message}")
    sys.exit(code)

def git(args):
    result = subprocess.run(
        ["git", "-C", str(root), *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else ""

if not root.exists():
    print(f"ship: root does not exist: {root}", file=sys.stderr)
    sys.exit(3)

git_root = git(["rev-parse", "--show-toplevel"])
target_root = Path(git_root).resolve() if git_root else root
current_head = git(["rev-parse", "--short", "HEAD"]) if git_root else "no-git"

if verdict_arg:
    verdict_file = Path(verdict_arg).resolve()
else:
    verdict_dir = target_root / ".bdc" / "evidence" / "verify"
    candidates = sorted(verdict_dir.glob("verify-*.json"), key=lambda p: p.stat().st_mtime, reverse=True) if verdict_dir.exists() else []
    verdict_file = candidates[0] if candidates else None

if not verdict_file or not verdict_file.exists():
    fail("missing verify verdict; run `bdc verify` first", 1)

try:
    record = json.loads(verdict_file.read_text(encoding="utf-8"))
except Exception as exc:
    fail(f"cannot read verify verdict: {exc}", 1)

if record.get("verdict") != "APPROVE":
    fail(f"latest verify verdict is {record.get('verdict')}; resolve blockers first", 1)

verified_head = record.get("verified_head", "")
if verified_head != current_head:
    fail(f"verify verdict is stale: verified {verified_head}, current {current_head}", 1)

print("GO: verified work is fresh for current HEAD")
print(f"Verified HEAD: {verified_head}")
print(f"Verdict file: {verdict_file}")
PY
