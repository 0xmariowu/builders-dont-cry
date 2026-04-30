#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
install-claude-hooks.sh --settings <path> [--bdc-root <path>] [--bdc-home <path>] [--dry-run]
USAGE
}

settings=""
bdc_root="$ROOT"
bdc_home=""
dry_run=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --settings) settings="$2"; shift 2 ;;
    --bdc-root) bdc_root="$2"; shift 2 ;;
    --bdc-home) bdc_home="$2"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'install-claude-hooks: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$settings" ]; then
  usage >&2
  exit 3
fi

python3 - "$settings" "$bdc_root" "$bdc_home" "$dry_run" <<'PY'
import json
import sys
from pathlib import Path

settings = Path(sys.argv[1]).expanduser().resolve()
bdc_root = Path(sys.argv[2]).expanduser().resolve()
raw_bdc_home = sys.argv[3]
dry_run = sys.argv[4] == "1"

if raw_bdc_home:
    bdc_home = Path(raw_bdc_home).expanduser().resolve()
elif settings.name == "settings.json" and settings.parent.name == ".claude":
    parent = settings.parent.parent
    if parent == Path.home():
        bdc_home = Path.home() / ".bdc"
    else:
        bdc_home = parent / ".bdc"
else:
    bdc_home = Path.home() / ".bdc"

def bash(script: str) -> str:
    return f'BDC_HOME="{bdc_home}" bash "{bdc_home}/scripts/{script}"'

def node(script: str) -> str:
    return f'BDC_HOME="{bdc_home}" node "{bdc_home}/scripts/{script}"'

def shell(command: str) -> str:
    return f'BDC_HOME="{bdc_home}" {command}'

entries = {
    "PreToolUse": [
        {"matcher": "Bash", "command": bash("block-destructive.sh")},
        {"matcher": "Bash(git push:*)", "command": bash("push-gate.sh")},
        {"matcher": "Bash(gh pr create:*)", "command": bash("push-gate.sh")},
        {"matcher": "Agent", "command": bash("agent-routing-guard.sh")},
    ],
    "PostToolUse": [
        {"matcher": "Edit|Write|MultiEdit", "command": node("post-edit-combined.js")},
        {"matcher": "Bash", "command": bash("bash-postuse-dispatcher.sh")},
    ],
    "PreCompact": [
        {"command": shell("printf '%s\\n' '[BDC] Run /handoff before compacting if this session changed durable project state.' >&2")},
    ],
    "SessionStart": [
        {"command": bash("session-start-roadmap.sh")},
        {"command": f'BDC_HOME="{bdc_home}" bash "{bdc_home}/scripts/worktree-cleanup.sh"; BDC_HOME="{bdc_home}" bash "{bdc_home}/scripts/orchestrator.sh"'},
        {"command": bash("session-start-watching.sh")},
        {"command": bash("session-start-backfill-watch.sh")},
        {"command": bash("session-resume-prompt.sh")},
    ],
    "UserPromptSubmit": [
        {"command": bash("pr-events-flush.sh")},
        {"command": bash("skill-trigger-hint.sh")},
    ],
}

deny = [
    "Read(**/.env)",
    "Read(**/.env.*)",
    "Read(**/secrets/**)",
    "Read(**/*secret*)",
    "Read(**/*credential*)",
    "Read(~/.config/*secret*)",
    "Read(**/*.pem)",
    "Read(**/*.key)",
    "Read(**/id_rsa)",
    "Read(**/id_ed25519)",
    "Write(**/.env)",
    "Write(**/.env.*)",
    "Write(**/secrets/**)",
    "Edit(**/.env)",
    "Edit(**/.env.*)",
    "Edit(**/secrets/**)",
    "Edit(~/.config/*secret*)",
]

if settings.exists():
    data = json.loads(settings.read_text(encoding="utf-8"))
else:
    data = {}

hooks = data.setdefault("hooks", {})
for event, bucket in list(hooks.items()):
    if not isinstance(bucket, list):
        continue
    cleaned = []
    for item in bucket:
        item_hooks = item.get("hooks", []) if isinstance(item, dict) else []
        commands = [h.get("command", "") for h in item_hooks if isinstance(h, dict)]
        if any("/runtime/claude-code-hook.sh" in command for command in commands):
            continue
        cleaned.append(item)
    hooks[event] = cleaned

for event, event_entries in entries.items():
    bucket = hooks.setdefault(event, [])
    existing = {
        h.get("command")
        for item in bucket
        for h in item.get("hooks", [])
        if isinstance(h, dict)
    }
    for item in event_entries:
        command = item["command"]
        if command in existing:
            continue
        record = {"hooks": [{"type": "command", "command": command}]}
        if "matcher" in item:
            record["matcher"] = item["matcher"]
        bucket.append(record)

permissions = data.setdefault("permissions", {})
deny_bucket = permissions.setdefault("deny", [])
for item in deny:
    if item not in deny_bucket:
        deny_bucket.append(item)

if dry_run:
    print(json.dumps(data, indent=2, sort_keys=True))
else:
    settings.parent.mkdir(parents=True, exist_ok=True)
    settings.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"install-claude-hooks: installed {settings}")
PY
