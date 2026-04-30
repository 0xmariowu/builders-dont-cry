#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
prompt="${*:-}"
if [ -z "$prompt" ] && [ ! -t 0 ]; then
  prompt="$(cat)"
fi

if [ -z "$prompt" ]; then
  printf 'skill-trigger-hint: usage: skill-trigger-hint.sh <prompt>\n' >&2
  exit 3
fi

route="$("$ROOT/core/scripts/route-intent.sh" "$prompt")"
python3 - "$route" <<'PY'
import json
import sys

route = json.loads(sys.argv[1])
workflow = route["workflow"]
skills = []
if workflow != "discussion":
    skills.append(workflow)
if workflow in {"execute", "plan"}:
    skills.append("verify")
if workflow == "ship":
    skills.extend(["verify", "ship"])
print(json.dumps({
    "schema_version": 1,
    "workflow": workflow,
    "skills": sorted(set(skills)),
    "forced": False,
}, sort_keys=True))
PY
