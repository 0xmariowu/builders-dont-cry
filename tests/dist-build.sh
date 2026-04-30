#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" build-dist --out "$tmp/dist" >/dev/null

test -f "$tmp/dist/claude-code/.claude-plugin/plugin.json"
test -f "$tmp/dist/claude-code/.claude/commands/idea.md"
test -f "$tmp/dist/claude-code/skills/verify/SKILL.md"
test -f "$tmp/dist/codex/.codex-plugin/plugin.json"
test -f "$tmp/dist/codex/skills/autoloop/SKILL.md"
test -f "$tmp/dist/codex/AGENTS.md"
test -f "$tmp/dist/cursor/.cursor/rules/bdc.mdc"
test -x "$tmp/dist/project/bin/bdc"

python3 - "$tmp/dist" <<'PY'
import json
import sys
from pathlib import Path

dist = Path(sys.argv[1])
for manifest in [
    dist / "claude-code/.claude-plugin/plugin.json",
    dist / "codex/.codex-plugin/plugin.json",
]:
    data = json.loads(manifest.read_text(encoding="utf-8"))
    assert data["name"] == "builders-dont-cry"
    assert data["interface"]["displayName"] == "Builders Don't Cry"
PY

printf 'dist-build: ok\n'
