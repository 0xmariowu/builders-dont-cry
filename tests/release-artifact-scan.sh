#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
private_denylist="${BDC_PRIVATE_DENYLIST:-}"

if [ -n "$private_denylist" ]; then
  if [ ! -f "$private_denylist" ]; then
    printf 'release-artifact-scan: BDC_PRIVATE_DENYLIST is not a file: %s\n' "$private_denylist" >&2
    exit 3
  fi
fi

run_release_check() {
  if [ -n "$private_denylist" ]; then
    "$ROOT/bin/bdc" release-check --private-denylist "$private_denylist" "$1" >/dev/null
  else
    "$ROOT/bin/bdc" release-check "$1" >/dev/null
  fi
}

run_history_scan() {
  if [ -n "$private_denylist" ]; then
    "$ROOT/tests/git-history-scan.sh" --repo "$1" --private-denylist "$private_denylist" >/dev/null
  else
    "$ROOT/tests/git-history-scan.sh" --repo "$1" >/dev/null
  fi
}

scan_pattern() {
  local pattern="$1"
  local path="$2"
  local out="$3"
  python3 - "$pattern" "$path" "$out" <<'PY'
import os
import re
import sys
from pathlib import Path

pattern = re.compile(sys.argv[1])
root = Path(sys.argv[2])
out = Path(sys.argv[3])
matches = []

def skip(path: Path) -> bool:
    parts = set(path.parts)
    if ".git" in parts or "dist" in parts or ".bdc" in parts:
        return True
    return path.name == "release-artifact-scan.sh" and path.parent.name == "tests"

paths = [root] if root.is_file() else sorted(p for p in root.rglob("*") if p.is_file())
for path in paths:
    if skip(path):
        continue
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        continue
    for idx, line in enumerate(text.splitlines(), 1):
        if pattern.search(line):
            matches.append(f"{path}:{idx}:{line}")

out.write_text("\n".join(matches) + ("\n" if matches else ""), encoding="utf-8")
sys.exit(0 if matches else 1)
PY
}

run_release_check "$ROOT"
if scan_pattern "BDC_GOAL|PROJECT_GOAL\\.md\\.template|# BDC Goal" "$ROOT" /tmp/bdc-goal-name-scan.out; then
  cat /tmp/bdc-goal-name-scan.out >&2
  printf 'release-artifact-scan: legacy goal template naming found\n' >&2
  exit 1
fi
if scan_pattern "Describe the current product|Criterion 1|Item 1|Decision 1|Risk 1" "$ROOT/core/templates/PROJECT_GOAL.md" /tmp/bdc-goal-placeholder-scan.out; then
  cat /tmp/bdc-goal-placeholder-scan.out >&2
  printf 'release-artifact-scan: project goal template still contains placeholder copy\n' >&2
  exit 1
fi
"$ROOT/bin/bdc" build-dist --out "$tmp/dist" >/dev/null
run_release_check "$tmp/dist"

tar -C "$ROOT" \
  --exclude .git \
  --exclude .bdc \
  --exclude dist \
  -czf "$tmp/bdc.tar.gz" .
mkdir "$tmp/archive"
tar -xzf "$tmp/bdc.tar.gz" -C "$tmp/archive"
run_release_check "$tmp/archive"

release_repo="$tmp/release-repo"
mkdir "$release_repo"
tar -xzf "$tmp/bdc.tar.gz" -C "$release_repo"
git -C "$release_repo" init >/dev/null
git -C "$release_repo" config user.email "bdc@example.com"
git -C "$release_repo" config user.name "BDC Release Test"
git -C "$release_repo" add .
git -C "$release_repo" commit -m "Initial public release" >/dev/null
run_history_scan "$release_repo"

printf 'release-artifact-scan: ok\n'
