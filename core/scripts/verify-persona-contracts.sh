#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
persona_dir="$ROOT/core/standards/personas"

python3 - "$persona_dir" <<'PY'
import sys
from pathlib import Path

persona_dir = Path(sys.argv[1])
required = ["code-reviewer.md", "test-engineer.md", "security-auditor.md"]
errors = []

for name in required:
    path = persona_dir / name
    if not path.exists():
        errors.append(f"{name}: missing")
        continue
    text = path.read_text(encoding="utf-8")
    for marker in ["## Contract", "Mode: read-only", "## Evidence Required", "## Stop Conditions"]:
        if marker not in text:
            errors.append(f"{name}: missing {marker}")

if errors:
    for error in errors:
        print(f"verify-persona-contracts: {error}", file=sys.stderr)
    sys.exit(1)

print("verify-persona-contracts: ok")
PY
