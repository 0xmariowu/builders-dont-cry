#!/usr/bin/env bash
set -euo pipefail

plan="${1:-}"

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  printf 'plan-lint: usage: plan-lint.sh <plan>\n' >&2
  exit 3
fi

python3 - "$plan" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

errors = []

def require_contains(marker: str) -> None:
    if marker not in text:
        errors.append(f"missing required marker: {marker}")

for marker in [
    "schema_version:",
    "plan_type: atomic-plan-core-v1",
    "target_root:",
    "## Goal",
    "## Background & Judgment",
    "## Task Sizing",
    "## Delivery Plan",
    "## Commit Policy",
    "## Features",
    "## Per-step oracle_source",
    "## Per-step stop conditions",
    "## Success Conditions",
    "## Falsification / Stop Conditions",
]:
    require_contains(marker)

target_match = re.search(r"^target_root:\s*(.+?)\s*$", text, re.M)
if not target_match or not target_match.group(1).strip():
    errors.append("target_root is empty")

combined_ids = set(re.findall(r"\bF\d{3}\.S\d+\b", text))
if not combined_ids:
    errors.append("no combined step ids found; expected ids like F001.S1")

bare_ids = set(re.findall(r"(?<![A-Z0-9.])S\d+\b", text))
if bare_ids:
    errors.append("bare step ids found; use combined ids like F001.S1")

step_lines = [
    line for line in text.splitlines()
    if re.search(r"- \[[ xX]\]\s+F\d{3}\.S\d+\b", line)
]
if not step_lines:
    errors.append("no executable checkbox steps found")

for line in step_lines:
    step_id = re.search(r"\bF\d{3}\.S\d+\b", line).group(0)
    if "Verify:" not in line:
        errors.append(f"{step_id} missing inline Verify command")
    if "Role:" not in line:
        errors.append(f"{step_id} missing inline Role")

def section_after(header: str) -> str:
    start = text.find(header)
    if start == -1:
        return ""
    rest = text[start + len(header):]
    next_header = re.search(r"\n## ", rest)
    return rest[: next_header.start()] if next_header else rest

oracle_section = section_after("## Per-step oracle_source")
stop_section = section_after("## Per-step stop conditions")

for step_id in combined_ids:
    if step_id not in oracle_section:
        errors.append(f"{step_id} missing oracle_source row")
    if step_id not in stop_section:
        errors.append(f"{step_id} missing stop-condition row")

invalid_oracle = re.search(r"\|\s*F\d{3}\.S\d+\s*\|\s*(none|tbd|inferred from implementation)\s*\|", oracle_section, re.I)
if invalid_oracle:
    errors.append("invalid oracle_source value")

if errors:
    for error in errors:
        print(f"plan-lint: {error}", file=sys.stderr)
    sys.exit(1)

print("plan-lint: ok")
PY
