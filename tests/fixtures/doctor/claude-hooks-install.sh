#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

settings="$tmp/settings.json"
"$ROOT/bin/bdc" install-claude-hooks --settings "$settings" --bdc-home "$tmp/.bdc" >/tmp/bdc-hooks-install.out
"$ROOT/bin/bdc" install-claude-hooks --settings "$settings" --bdc-home "$tmp/.bdc" >/tmp/bdc-hooks-install-2.out

python3 - "$settings" "$tmp/.bdc" <<'PY'
import json
import sys
from pathlib import Path

settings = Path(sys.argv[1])
bdc_home = Path(sys.argv[2]).resolve()
data = json.loads(settings.read_text(encoding="utf-8"))
hooks = data["hooks"]

required = {
    "PreToolUse": ["Bash", "Bash(git push:*)", "Bash(gh pr create:*)", "Agent"],
    "PostToolUse": ["Edit|Write|MultiEdit", "Bash"],
    "PreCompact": [None],
    "SessionStart": [None],
    "UserPromptSubmit": [None],
}

for event, matchers in required.items():
    assert event in hooks, event
    found = [item.get("matcher") for item in hooks[event]]
    for matcher in matchers:
        assert matcher in found, (event, matcher, found)

routes = [
    (event, item.get("matcher"), h["command"])
    for event, items in hooks.items()
    for item in items
    for h in item.get("hooks", [])
]
assert len(routes) == len(set(routes)), "duplicate hook routes"
commands = [command for _, _, command in routes]
assert not any("/runtime/claude-code-hook.sh" in command for command in commands)
assert any(str(bdc_home / "scripts/block-destructive.sh") in command for command in commands)
assert any(str(bdc_home / "scripts/session-resume-prompt.sh") in command for command in commands)
assert "Read(**/.env)" in data["permissions"]["deny"]
assert "Write(**/secrets/**)" in data["permissions"]["deny"]
PY

printf 'claude-hooks-install: ok\n'
