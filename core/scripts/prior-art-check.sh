#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
prior-art-check.sh --root <path> [--query <text>] [--source <path> ...]
USAGE
}

root="."
query=""
sources=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --query) query="$2"; shift 2 ;;
    --source) sources+=("$2"); shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'prior-art-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python_args=("$root" "$query")
if [ "${#sources[@]}" -gt 0 ]; then
  python_args+=("${sources[@]}")
fi

python3 - "${python_args[@]}" <<'PY'
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

root = Path(sys.argv[1]).resolve()
query = sys.argv[2].lower()
sources = [Path(arg) for arg in sys.argv[3:]]

if not root.exists():
    print(f"prior-art-check: root does not exist: {root}", file=sys.stderr)
    sys.exit(3)

default_sources = [root / ".bdc" / "handoffs", root / ".bdc" / "plans"]
all_sources = sources or default_sources
matches = []
checked = []

for source in all_sources:
    path = source if source.is_absolute() else (root / source)
    if not path.exists():
        continue
    checked.append(str(path))
    files = [path] if path.is_file() else sorted(path.rglob("*"))
    for item in files:
        if not item.is_file() or item.name.startswith("."):
            continue
        try:
            text = item.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        haystack = text.lower()
        if not query or query in haystack:
            matches.append(str(item))

status = "not_configured" if not checked else ("found" if matches else "none_found")
record = {
    "schema_version": 1,
    "status": status,
    "query": query,
    "checked": checked,
    "matches": matches[:20],
    "created_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
}

state_dir = root / ".bdc" / "state"
state_dir.mkdir(parents=True, exist_ok=True)
path = state_dir / "prior-art.json"
path.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(f"prior-art-check: {status}")
print(path)
PY
