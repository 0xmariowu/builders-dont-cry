#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
install-claude-hooks.sh --settings <path> [--bdc-root <path>] [--dry-run]
USAGE
}

settings=""
bdc_root="$ROOT"
dry_run=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --settings) settings="$2"; shift 2 ;;
    --bdc-root) bdc_root="$2"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'install-claude-hooks: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$settings" ]; then
  usage >&2
  exit 3
fi

python3 - "$settings" "$bdc_root" "$dry_run" <<'PY'
import json
import sys
from pathlib import Path

settings = Path(sys.argv[1]).expanduser().resolve()
bdc_root = Path(sys.argv[2]).expanduser().resolve()
dry_run = sys.argv[3] == "1"

hook = f'bash "{bdc_root}/runtime/claude-code-hook.sh"'

entries = {
    "PreToolUse": [
        {"matcher": "Bash", "command": f"{hook} pre-tool-use bash"},
        {"matcher": "Bash(git push:*)", "command": f"{hook} pre-tool-use publish"},
        {"matcher": "Bash(gh pr create:*)", "command": f"{hook} pre-tool-use publish"},
        {"matcher": "Agent", "command": f"{hook} pre-tool-use agent"},
    ],
    "PostToolUse": [
        {"matcher": "Edit|Write|MultiEdit", "command": f"{hook} post-tool-use edit"},
        {"matcher": "Bash", "command": f"{hook} post-tool-use bash"},
    ],
    "PreCompact": [
        {"command": f"{hook} pre-compact"},
    ],
    "SessionStart": [
        {"command": f"{hook} session-start"},
    ],
    "UserPromptSubmit": [
        {"command": f"{hook} user-prompt-submit"},
    ],
    "SessionEnd": [
        {"command": f"{hook} session-end"},
    ],
}

deny = [
    "Read(**/.env)",
    "Read(**/.env.*)",
    "Read(**/secrets/**)",
    "Read(**/*secret*)",
    "Read(**/*credential*)",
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
]

if settings.exists():
    data = json.loads(settings.read_text(encoding="utf-8"))
else:
    data = {}

hooks = data.setdefault("hooks", {})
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
