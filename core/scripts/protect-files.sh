#!/usr/bin/env bash
set -euo pipefail

paths=()
allow=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --path) paths+=("$2"); shift 2 ;;
    --allow) allow=1; shift ;;
    -h|--help)
      printf 'protect-files.sh --path <path> [--allow]\n'
      exit 0
      ;;
    *) printf 'protect-files: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ "${#paths[@]}" -eq 0 ]; then
  printf 'protect-files: at least one --path is required\n' >&2
  exit 3
fi

python3 - "$allow" ${paths[@]+"${paths[@]}"} <<'PY'
import fnmatch
import sys
from pathlib import Path

allow = sys.argv[1] == "1"
paths = [Path(item) for item in sys.argv[2:]]
patterns = [
    ".env",
    ".env.*",
    "*.pem",
    "*.key",
    "id_rsa",
    "id_ed25519",
    ".git/*",
    "auth.json",
    "history.jsonl",
]
blocked = []
for path in paths:
    rel = path.as_posix().lstrip("./")
    name = path.name
    if any(fnmatch.fnmatch(rel, pattern) or fnmatch.fnmatch(name, pattern) for pattern in patterns):
        blocked.append(rel)

if blocked and not allow:
    for item in blocked:
        print(f"protect-files: protected path: {item}", file=sys.stderr)
    sys.exit(1)

print("protect-files: ok" + (" approved" if blocked else ""))
PY
