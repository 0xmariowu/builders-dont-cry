#!/usr/bin/env bash
set -euo pipefail

plan="${1:-}"

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  printf 'interface-contract-check: usage: interface-contract-check.sh <plan>\n' >&2
  exit 3
fi

python3 - "$plan" <<'PY'
import re
import sys
from pathlib import Path

plan = Path(sys.argv[1])
text = plan.read_text(encoding="utf-8")
interface_mentions = re.search(r"\b(interface|api|schema|hook payload|cli command|adapter)\b", text, re.I)
section_start = text.find("## Interface Contract")

if not interface_mentions and section_start == -1:
    print("interface-contract-check: skipped")
    sys.exit(0)

if section_start == -1:
    print("interface-contract-check: missing ## Interface Contract", file=sys.stderr)
    sys.exit(1)

section = text[section_start:]
next_header = re.search(r"\n## ", section[len("## Interface Contract"):])
if next_header:
    section = section[: len("## Interface Contract") + next_header.start()]

required = [
    "Current behavior",
    "Proposed behavior",
    "Compatibility expectation",
    "Migration or rollback path",
    "Verification command",
]
errors = []
for label in required:
    match = re.search(rf"^\s*[-*]?\s*{re.escape(label)}:\s*(.+)$", section, re.M)
    if not match:
        errors.append(f"missing {label}")
        continue
    value = match.group(1).strip()
    if len(value) < 5 or value.lower() in {"tbd", "none", "n/a"}:
        errors.append(f"{label} is not concrete")

if errors:
    for error in errors:
        print(f"interface-contract-check: {error}", file=sys.stderr)
    sys.exit(1)

print("interface-contract-check: ok")
PY
