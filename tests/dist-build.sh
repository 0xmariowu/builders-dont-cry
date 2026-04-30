#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" build-dist --out "$tmp/dist" >/dev/null

test -f "$tmp/dist/claude-code/.claude-plugin/plugin.json"
test -f "$tmp/dist/claude-code/hooks/hooks.json"
test -x "$tmp/dist/claude-code/runtime/claude-code-hook.sh"
test -f "$tmp/dist/claude-code/core/scripts/push-gate.sh"
test -f "$tmp/dist/claude-code/.claude/commands/idea.md"
test -f "$tmp/dist/claude-code/agents/verify-code-reviewer.md"
test -f "$tmp/dist/claude-code/agents/verify-security-auditor.md"
test -f "$tmp/dist/claude-code/agents/verify-test-engineer.md"
test -f "$tmp/dist/claude-code/skills/verify/SKILL.md"
test -f "$tmp/dist/codex/.codex-plugin/plugin.json"
test -f "$tmp/dist/codex/agents/verify-code-reviewer.md"
test -f "$tmp/dist/codex/skills/autoloop/SKILL.md"
test -f "$tmp/dist/codex/AGENTS.md"
test -f "$tmp/dist/cursor/.cursor/rules/bdc.mdc"
test -x "$tmp/dist/project/bin/bdc"

python3 - "$tmp/dist" <<'PY'
import json
import sys
from pathlib import Path

dist = Path(sys.argv[1])

claude = json.loads((dist / "claude-code/.claude-plugin/plugin.json").read_text(encoding="utf-8"))
assert claude["name"] == "builders-dont-cry"
assert "interface" not in claude
allowed_claude = {
    "name",
    "version",
    "description",
    "author",
    "homepage",
    "repository",
    "license",
    "commands",
    "skills",
}
unknown = set(claude) - allowed_claude
assert not unknown, unknown

codex = json.loads((dist / "codex/.codex-plugin/plugin.json").read_text(encoding="utf-8"))
assert codex["name"] == "builders-dont-cry"
assert codex["interface"]["displayName"] == "Builders Don't Cry"
PY

if command -v claude >/dev/null 2>&1; then
  claude plugin validate "$tmp/dist/claude-code" >/tmp/bdc-claude-plugin-validate.out
  grep -q "Validation passed" /tmp/bdc-claude-plugin-validate.out
fi

printf 'dist-build: ok\n'
