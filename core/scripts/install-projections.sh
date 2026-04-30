#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
target="${1:-.}"
target="$(cd "$target" && pwd)"

merge_marker() {
  local dest="$1"
  local src="$2"
  mkdir -p "$(dirname "$dest")"
  if [ ! -e "$dest" ]; then
    cp "$src" "$dest"
    return 0
  fi
  if grep -q '<!-- BEGIN BDC -->' "$dest" && grep -q '<!-- END BDC -->' "$dest"; then
    python3 - "$dest" "$src" <<'PY'
import re
import sys
from pathlib import Path

dest = Path(sys.argv[1])
src = Path(sys.argv[2])
current = dest.read_text(encoding="utf-8")
block = src.read_text(encoding="utf-8")
updated = re.sub(r"<!-- BEGIN BDC -->.*?<!-- END BDC -->", block.strip(), current, flags=re.S)
dest.write_text(updated.rstrip() + "\n", encoding="utf-8")
PY
    return 0
  fi
  {
    printf '\n'
    cat "$src"
  } >> "$dest"
}

merge_marker "$target/CLAUDE.md" "$ROOT/adapters/claude-code/CLAUDE.md"
merge_marker "$target/AGENTS.md" "$ROOT/adapters/codex/AGENTS.md"
mkdir -p "$target/.cursor/rules"
cp "$ROOT/adapters/cursor/bdc.mdc" "$target/.cursor/rules/bdc.mdc"

printf 'install-projections: installed BDC host projections in %s\n' "$target"
