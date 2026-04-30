#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
artifact-contract-check.sh --path <file-or-directory> [--path <file-or-directory>]...
USAGE
}

paths=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    --path) paths+=("$2"); shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'artifact-contract-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ "${#paths[@]}" -eq 0 ]; then
  usage >&2
  exit 3
fi

python3 - "${paths[@]}" <<'PY'
import json
import re
import sys
from pathlib import Path

input_paths = [Path(item) for item in sys.argv[1:]]
errors = []
checked = 0

def add_error(path: Path, message: str) -> None:
    errors.append(f"{path}: {message}")

def iter_files(path: Path):
    if path.is_dir():
        for child in sorted(path.rglob("*")):
            if child.is_file() and child.suffix in {".md", ".json", ".jsonl", ".sh"}:
                yield child
    elif path.is_file():
        yield path
    else:
        add_error(path, "path does not exist")

for base in input_paths:
    for path in iter_files(base):
        checked += 1
        text = path.read_text(encoding="utf-8")
        if not text.strip():
            add_error(path, "artifact is empty")
            continue
        if re.search(r"/(?:Users|home)/[^ \t\n\r\"'`]+", text):
            add_error(path, "artifact contains private naming or paths")
        if path.suffix == ".json":
            try:
                data = json.loads(text)
            except json.JSONDecodeError as exc:
                add_error(path, f"invalid JSON: {exc}")
                continue
            if not isinstance(data, dict) or "schema_version" not in data:
                add_error(path, "JSON artifact needs schema_version")
        elif path.suffix == ".jsonl":
            for line_number, raw in enumerate(text.splitlines(), 1):
                if not raw.strip():
                    continue
                try:
                    data = json.loads(raw)
                except json.JSONDecodeError as exc:
                    add_error(path, f"line {line_number}: invalid JSON: {exc}")
                    continue
                if not isinstance(data, dict) or "schema_version" not in data:
                    add_error(path, f"line {line_number}: record needs schema_version")
        elif path.suffix == ".md":
            has_title = text.lstrip().startswith("# ") or text.lstrip().startswith("---")
            has_section = "\n## " in text or text.lstrip().startswith("## ")
            if not has_title:
                add_error(path, "markdown artifact needs a title or frontmatter")
            if not has_section:
                add_error(path, "markdown artifact needs at least one section")
        elif path.suffix == ".sh":
            if not text.startswith("#!/usr/bin/env bash"):
                add_error(path, "shell artifact needs bash shebang")
            if "set -euo pipefail" not in text:
                add_error(path, "shell artifact needs set -euo pipefail")

if errors:
    for error in errors:
        print(f"artifact-contract-check: {error}", file=sys.stderr)
    sys.exit(1)

print(f"artifact-contract-check: ok checked={checked}")
PY
