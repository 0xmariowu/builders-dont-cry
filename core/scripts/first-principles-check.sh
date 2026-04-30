#!/usr/bin/env bash
set -euo pipefail

plan="${1:-}"

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  printf 'first-principles-check: usage: first-principles-check.sh <plan>\n' >&2
  exit 3
fi

python3 - "$plan" <<'PY'
import re
import sys
from pathlib import Path

plan = Path(sys.argv[1])
text = plan.read_text(encoding="utf-8")
required = [
    "Desired invariant",
    "Hard constraints",
    "Removable parts",
    "Smallest mechanism",
    "Attack point",
    "Decision boundary",
]

def section_after(header: str) -> str:
    start = text.find(header)
    if start == -1:
        return ""
    rest = text[start + len(header):]
    match = re.search(r"\n## ", rest)
    return rest[: match.start()] if match else rest

section = section_after("## First Principles")
errors = []
if not section:
    errors.append("missing ## First Principles")

for label in required:
    match = re.search(rf"^\s*[-*]?\s*{re.escape(label)}:\s*(.+)$", section, re.M)
    if not match:
        errors.append(f"missing {label}")
        continue
    value = match.group(1).strip()
    if len(value) < 8 or value.lower() in {"tbd", "n/a", "generic", "same as above"}:
        errors.append(f"{label} is not concrete")

if errors:
    for error in errors:
        print(f"first-principles-check: {error}", file=sys.stderr)
    sys.exit(1)

print("first-principles-check: ok")
PY
