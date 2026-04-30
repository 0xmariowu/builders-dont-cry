#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
target="."

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target) target="$2"; shift 2 ;;
    -h|--help)
      printf 'uninstall.sh [--target <project>]\n'
      exit 0
      ;;
    *) printf 'uninstall.sh: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

remove_marker_block() {
  local file="$1"
  [ -f "$file" ] || return 0
  python3 - "$file" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
updated = re.sub(r"\n?<!-- BEGIN BDC -->.*?<!-- END BDC -->\n?", "\n", text, flags=re.S).strip() + "\n"
path.write_text(updated, encoding="utf-8")
PY
}

if [ -L "$HOME/.local/bin/bdc" ] && [ "$(readlink "$HOME/.local/bin/bdc")" = "$ROOT/bin/bdc" ]; then
  rm "$HOME/.local/bin/bdc"
  printf 'uninstall.sh: removed ~/.local/bin/bdc\n'
else
  printf 'uninstall.sh: no managed ~/.local/bin/bdc symlink found\n'
fi

if [ -L "$target/.bdc/bin/bdc" ] && [ "$(readlink "$target/.bdc/bin/bdc")" = "$ROOT/bin/bdc" ]; then
  rm "$target/.bdc/bin/bdc"
  printf 'uninstall.sh: removed project .bdc/bin/bdc\n'
fi

remove_marker_block "$target/CLAUDE.md"
remove_marker_block "$target/AGENTS.md"
if [ -f "$target/.cursor/rules/bdc.mdc" ]; then
  rm "$target/.cursor/rules/bdc.mdc"
  printf 'uninstall.sh: removed Cursor BDC rule\n'
fi
