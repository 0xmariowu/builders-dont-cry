#!/usr/bin/env bash
set -euo pipefail

paths=("$@")
if [ "${#paths[@]}" -eq 0 ]; then
  paths=(core/standards core/skills)
fi

python3 - "${paths[@]}" <<'PY'
import sys
from pathlib import Path

errors = []
for raw in sys.argv[1:]:
    path = Path(raw)
    files = [path] if path.is_file() else sorted(path.rglob("*.md"))
    for file in files:
        text = file.read_text(encoding="utf-8")
        if not text.strip():
            errors.append(f"{file}: empty")
            continue
        if file.name == "SKILL.md":
            if not text.startswith("---"):
                errors.append(f"{file}: missing frontmatter")
            if "description:" not in text:
                errors.append(f"{file}: missing description")
            if "##" not in text:
                errors.append(f"{file}: missing sections")
        elif not text.lstrip().startswith("#"):
            errors.append(f"{file}: missing title")

if errors:
    for error in errors:
        print(f"rule-lint: {error}", file=sys.stderr)
    sys.exit(1)
print("rule-lint: ok")
PY
