#!/usr/bin/env bash
set -euo pipefail

route="${1:-}"
if [ -z "$route" ] || [ ! -f "$route" ]; then
  printf 'agent-routing-guard: usage: agent-routing-guard.sh <route.json>\n' >&2
  exit 3
fi

python3 - "$route" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text(encoding="utf-8"))
errors = []

if data.get("schema_version") != 1:
    errors.append("schema_version must be 1")

agents = data.get("agents")
if not isinstance(agents, list) or not agents:
    errors.append("agents must be a non-empty array")
    agents = []

write_owners = {}
for idx, agent in enumerate(agents):
    name = agent.get("name") or f"agent-{idx}"
    mode = agent.get("mode")
    role = agent.get("role")
    scope = agent.get("write_scope")
    if not role:
        errors.append(f"{name}: missing role")
    if mode not in {"read-only", "write"}:
        errors.append(f"{name}: mode must be read-only or write")
    if not isinstance(scope, list):
        errors.append(f"{name}: write_scope must be an array")
        continue
    if mode == "read-only" and scope:
        errors.append(f"{name}: read-only agent cannot have write_scope")
    if mode == "write" and not scope:
        errors.append(f"{name}: write agent needs write_scope")
    for item in scope:
        owner = write_owners.setdefault(item, name)
        if owner != name:
            errors.append(f"{name}: write_scope conflicts with {owner}: {item}")

if errors:
    for error in errors:
        print(f"agent-routing-guard: {error}", file=sys.stderr)
    sys.exit(1)

print("agent-routing-guard: ok")
PY
