#!/usr/bin/env bash
set -euo pipefail

TARGET_ROOT="${TARGET_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)}"
KERNEL="$TARGET_ROOT/CLAUDE.md"

python3 - "$KERNEL" <<'PY'
from __future__ import annotations

import re
import sys
from pathlib import Path

kernel = Path(sys.argv[1])
required_sections = [
    "## Language",
    "## Intent",
    "## Safety",
    "## Planning",
    "## Evidence",
    "## Filesystem",
    "## Coding",
]
failures = []

if not kernel.is_file():
    print(f"FAIL Check A: missing {kernel}")
    print("FAIL Check B: 0/7 required sections present")
    print("FAIL Check C: missing CLAUDE.md")
    print("[claude-md-slim-check] FAIL: 3 check(s) failed")
    raise SystemExit(1)

text = kernel.read_text(encoding="utf-8")
line_count = len(text.splitlines())

if line_count > 200:
    failures.append(f"FAIL Check A: {line_count} lines (budget 200)")

present = sum(
    1
    for section in required_sections
    if re.search(rf"^{re.escape(section)}$", text, re.MULTILINE)
)
if present != len(required_sections):
    failures.append(f"FAIL Check B: {present}/7 required sections present")

workflow_tokens = len(
    re.findall(
        r"(?<![A-Za-z0-9_])(plan|execute|verify|ship)(?![A-Za-z0-9_])",
        text,
        re.IGNORECASE,
    )
)
if workflow_tokens > 5:
    failures.append(f"FAIL Check C: {workflow_tokens} workflow tokens (budget 5)")

if failures:
    for failure in failures:
        print(failure)
    print(f"[claude-md-slim-check] FAIL: {len(failures)} check(s) failed")
    raise SystemExit(1)

print(
    f"[claude-md-slim-check] OK: lines={line_count} "
    f"sections=7/7 workflow_tokens={workflow_tokens}/5"
)
PY
