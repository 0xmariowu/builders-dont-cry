#!/usr/bin/env bash
set -euo pipefail

root="${1:-.}"

python3 - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
kernel = root / "core/kernel.md"
errors = []
if not kernel.exists():
    errors.append("missing core/kernel.md")
else:
    anchors = set(re.findall(r"shared-anchor:([a-z0-9_-]+)", kernel.read_text(encoding="utf-8")))
    for rel in ["adapters/claude-code/CLAUDE.md", "adapters/codex/AGENTS.md", "adapters/cursor/bdc.mdc"]:
        path = root / rel
        if not path.exists():
            errors.append(f"{rel}: missing")
            continue
        text = path.read_text(encoding="utf-8")
        missing = [anchor for anchor in sorted(anchors) if f"shared-anchor:{anchor}" not in text]
        if missing:
            errors.append(f"{rel}: missing anchors {', '.join(missing)}")
        if "<!-- BEGIN BDC -->" not in text or "<!-- END BDC -->" not in text:
            errors.append(f"{rel}: missing BDC marker block")

if errors:
    for error in errors:
        print(f"host-projection-hygiene: {error}", file=sys.stderr)
    sys.exit(1)
print("host-projection-hygiene: ok")
PY
