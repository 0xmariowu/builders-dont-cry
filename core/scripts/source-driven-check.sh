#!/usr/bin/env bash
set -euo pipefail

plan="${1:-}"

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  printf 'source-driven-check: usage: source-driven-check.sh <plan>\n' >&2
  exit 3
fi

python3 - "$plan" <<'PY'
import re
import sys
from pathlib import Path

plan = Path(sys.argv[1]).resolve()
text = plan.read_text(encoding="utf-8")
errors = []

target_match = re.search(r"^> Target root:\s*(.+?)\s*$", text, re.M)
if not target_match:
    target_match = re.search(r"^target_root:\s*(.+?)\s*$", text, re.M)
target_root = plan.parent
if target_match:
    raw = Path(target_match.group(1).strip())
    target_root = raw if raw.is_absolute() else (plan.parent / raw).resolve()

section_start = text.find("## Source-Driven Checks")
if section_start == -1:
    print("source-driven-check: skipped")
    sys.exit(0)

section = text[section_start:]
next_header = re.search(r"\n## ", section[len("## Source-Driven Checks"):])
if next_header:
    section = section[: len("## Source-Driven Checks") + next_header.start()]

rows = []
for line in section.splitlines():
    if not line.strip().startswith("|"):
        continue
    cells = [cell.strip().strip("`") for cell in line.strip().strip("|").split("|")]
    if len(cells) < 2 or cells[0].lower() in {"step", "---"}:
        continue
    rows.append((cells[0], cells[1]))

if not rows:
    errors.append("Source-Driven Checks has no rows")

invalid = {"", "none", "tbd", "inferred from implementation", "memory"}
for step, source in rows:
    if source.lower() in invalid:
        errors.append(f"{step}: invalid source")
        continue
    if source.startswith(("http://", "https://")):
        continue
    source_path = Path(source)
    if not source_path.is_absolute():
        source_path = (target_root / source_path).resolve()
    if not source_path.exists():
        errors.append(f"{step}: source does not exist: {source}")

if errors:
    for error in errors:
        print(f"source-driven-check: {error}", file=sys.stderr)
    sys.exit(1)

print("source-driven-check: ok")
PY
