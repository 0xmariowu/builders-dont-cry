#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
model-router.sh --role <role> --host <claude-code|codex|cursor> [--config <path>]
USAGE
}

role=""
host=""
config=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --role) role="$2"; shift 2 ;;
    --host) host="$2"; shift 2 ;;
    --config) config="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'model-router: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$role" ] || [ -z "$host" ]; then
  usage >&2
  exit 3
fi

python3 - "$role" "$host" "$config" <<'PY'
import json
import re
import sys
from pathlib import Path

role, host, config = sys.argv[1:4]
default = {
    "claude-code": {
        "orchestration": "claude-code/default",
        "coding": "claude-code/coding-agent",
        "review": "claude-code/reviewer",
        "docs": "claude-code/default",
    },
    "codex": {
        "orchestration": "codex/default",
        "coding": "codex/coding",
        "review": "codex/review",
        "docs": "codex/default",
    },
    "cursor": {
        "orchestration": "cursor/cli-fallback",
        "coding": "cursor/cli-fallback",
        "review": "cursor/cli-fallback",
        "docs": "cursor/cli-fallback",
    },
}

overrides = {}
if config:
    path = Path(config)
    if path.exists():
        for raw in path.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            match = re.match(r"([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+):\s*(.+)$", line)
            if match:
                overrides[(match.group(1), match.group(2))] = match.group(3).strip()

if host not in default:
    print(f"model-router: unsupported host: {host}", file=sys.stderr)
    sys.exit(2)

executor = overrides.get((host, role)) or default[host].get(role) or default[host]["orchestration"]
source = "config" if (host, role) in overrides else "default"
print(json.dumps({
    "schema_version": 1,
    "host": host,
    "role": role,
    "executor": executor,
    "source": source,
}, sort_keys=True))
PY
