#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
release-check.sh [--private-denylist <file>] [path]
USAGE
}

target="."
private_denylist=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --private-denylist) private_denylist="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    --*) printf 'release-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
    *) target="$1"; shift ;;
  esac
done

if [ ! -d "$target" ]; then
  printf 'release-check: path is not a directory: %s\n' "$target" >&2
  exit 3
fi

if [ -n "$private_denylist" ] && [ ! -f "$private_denylist" ]; then
  printf 'release-check: private denylist missing: %s\n' "$private_denylist" >&2
  exit 3
fi

python3 - "$target" "$private_denylist" <<'PY'
import re
import sys
from pathlib import Path

target = Path(sys.argv[1]).resolve()
private_denylist = sys.argv[2]

patterns = [
    r"/(?:Users|home)/[^ \t\n\r\"'`]+",
    r"\b[A-Z][A-Z0-9_]*_API_KEY\s*=",
    r"BEGIN (?:RSA|OPENSSH|EC) PRIVATE KEY",
    r"\bsk-[A-Za-z0-9_-]{20,}",
    r"\bghp_[A-Za-z0-9_]{20,}",
    r"\bgithub_pat_[A-Za-z0-9_]{20,}",
]

if private_denylist:
    for raw in Path(private_denylist).read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        patterns.append(re.escape(line))

compiled = re.compile("|".join(f"(?:{pattern})" for pattern in patterns))
skip_dirs = {".git", ".bdc", "__pycache__"}
matches = []

for path in sorted(target.rglob("*")):
    if not path.is_file():
        continue
    rel_parts = path.relative_to(target).parts
    if any(part in skip_dirs for part in rel_parts):
        continue
    if path.name == ".DS_Store":
        continue
    try:
        data = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        continue
    for lineno, line in enumerate(data.splitlines(), 1):
        if compiled.search(line):
            matches.append(f"{path.relative_to(target)}:{lineno}:{line[:200]}")

if matches:
    print("release-check: private or secret-like content found", file=sys.stderr)
    for match in matches:
        print(match, file=sys.stderr)
    sys.exit(2)

print("release-check: ok")
PY
