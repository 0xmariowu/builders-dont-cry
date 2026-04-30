#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
persona_dir="$ROOT/core/standards/personas"

python3 - "$persona_dir" <<'PY'
import sys
from pathlib import Path

persona_dir = Path(sys.argv[1])
required = {
    "code-reviewer.md": [
        "# Code Reviewer Persona Contract",
        "## Scope",
        "## Confidence Policy",
        "## Output",
        "## Rules",
        "Verdict: APPROVE | REQUEST_CHANGES",
        "Do not approve a diff you did not inspect.",
    ],
    "test-engineer.md": [
        "# Test Engineer Persona Contract",
        "## Scope",
        "## Prove-It Bug Flow",
        "## Output",
        "## Rules",
        "Verdict: SUFFICIENT | GAPS_FOUND | NEEDS_RED_FIRST",
        "A test that never fails is as useless as a test that always fails.",
    ],
    "security-auditor.md": [
        "# Security Auditor Persona Contract",
        "## Scope",
        "## Severity",
        "## Confidence Policy",
        "## Output",
        "## Rules",
        "Verdict: APPROVE | REQUEST_CHANGES",
        "Refer to secrets by environment variable name only.",
    ],
}
errors = []

for name, markers in required.items():
    path = persona_dir / name
    if not path.exists():
        errors.append(f"{name}: missing")
        continue
    text = path.read_text(encoding="utf-8")
    for marker in markers:
        if marker not in text:
            errors.append(f"{name}: missing {marker}")

if errors:
    for error in errors:
        print(f"verify-persona-contracts: {error}", file=sys.stderr)
    sys.exit(1)

print("verify-persona-contracts: ok")
PY
