#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="."
mock_state=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --mock-state) mock_state="$2"; shift 2 ;;
    -h|--help)
      printf 'pr-watch-backfill.sh --mock-state <json> [--root <path>]\n'
      exit 0
      ;;
    *) printf 'pr-watch-backfill: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$mock_state" ]; then
  printf 'pr-watch-backfill: --mock-state is required for deterministic public runtime\n' >&2
  exit 3
fi

python3 - "$ROOT" "$root" "$mock_state" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

repo_root = Path(sys.argv[1])
root = sys.argv[2]
path = Path(sys.argv[3])
data = json.loads(path.read_text(encoding="utf-8"))
if isinstance(data, dict):
    data = data.get("prs", [])
registered = 0
for item in data:
    repo = str(item.get("repo", ""))
    pr = str(item.get("pr", ""))
    state = str(item.get("state", "OPEN")).upper()
    if not repo or not pr or state not in {"OPEN", "MERGED"}:
        continue
    result = subprocess.run(
        [str(repo_root / "core/scripts/watch-pr.sh"), "register", repo, pr, "--reason", "backfill", "--root", root],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
    )
    if result.returncode != 0:
        print(result.stderr, end="", file=sys.stderr)
        sys.exit(result.returncode)
    registered += 1
print(f"pr-watch-backfill: ok registered={registered}")
PY
