#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="${1:-.}"
denylist=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo) repo="$2"; shift 2 ;;
    --private-denylist) denylist="$2"; shift 2 ;;
    -h|--help)
      printf 'git-history-scan.sh --repo <path> [--private-denylist <file>]\n'
      exit 0
      ;;
    *) repo="$1"; shift ;;
  esac
done

if ! git -C "$repo" rev-parse --git-dir >/dev/null 2>&1; then
  printf 'git-history-scan: not a git repository: %s\n' "$repo" >&2
  exit 3
fi

python3 - "$repo" "$denylist" "$ROOT" <<'PY'
import re
import subprocess
import sys
from pathlib import Path

repo = Path(sys.argv[1]).resolve()
denylist = sys.argv[2]
root = Path(sys.argv[3]).resolve()

patterns = [
    r"/(?:Users|home)/[^ \t\n\r\"'`]+",
    r"\b[A-Z][A-Z0-9_]*_API_KEY\s*=",
    r"BEGIN (?:RSA|OPENSSH|EC) PRIVATE KEY",
    r"\bsk-[A-Za-z0-9_-]{20,}",
    r"\bghp_[A-Za-z0-9_]{20,}",
    r"\bgithub_pat_[A-Za-z0-9_]{20,}",
]
if denylist:
    for raw in Path(denylist).read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            patterns.append(re.escape(line))

compiled = re.compile("|".join(f"(?:{pattern})" for pattern in patterns))
commits = subprocess.run(
    ["git", "-C", str(repo), "rev-list", "--all"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
    check=True,
).stdout.splitlines()

matches = []
for commit in commits:
    tree = subprocess.run(
        ["git", "-C", str(repo), "ls-tree", "-r", "--name-only", commit],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    if tree.returncode != 0:
        sys.exit(tree.returncode)
    for rel in tree.stdout.splitlines():
        blob = subprocess.run(
            ["git", "-C", str(repo), "show", f"{commit}:{rel}"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        if blob.returncode != 0:
            continue
        try:
            text = blob.stdout.decode("utf-8")
        except UnicodeDecodeError:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            if compiled.search(line):
                matches.append(f"{commit}:{rel}:{lineno}:{line[:200]}")

if matches:
    print("git-history-scan: private or secret-like content found in history", file=sys.stderr)
    for item in matches[:50]:
        print(item[:240], file=sys.stderr)
    if len(matches) > 50:
        print(f"... {len(matches) - 50} more match(es)", file=sys.stderr)
    sys.exit(2)

print(f"git-history-scan: ok commits={len(commits)}")
PY
