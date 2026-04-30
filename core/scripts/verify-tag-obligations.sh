#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
verify-tag-obligations.sh --plan <plan.md> --verify <verify.json>
USAGE
}

plan=""
verify=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --plan) plan="$2"; shift 2 ;;
    --verify) verify="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'verify-tag-obligations: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$plan" ] || [ -z "$verify" ]; then
  usage >&2
  exit 3
fi

python3 - "$plan" "$verify" <<'PY'
import json
import re
import sys
from pathlib import Path

plan = Path(sys.argv[1])
verify = Path(sys.argv[2])
errors = []

if not plan.exists():
    errors.append(f"plan missing: {plan}")
if not verify.exists():
    errors.append(f"verify record missing: {verify}")
if errors:
    for error in errors:
        print(f"verify-tag-obligations: {error}", file=sys.stderr)
    sys.exit(3)

plan_text = plan.read_text(encoding="utf-8").lower()
tags = set()
for match in re.finditer(r"^tags?:\s*(.+)$", plan_text, re.M):
    raw = match.group(1)
    for item in re.split(r"[,\[\]\s]+", raw):
        item = item.strip().strip("#:")
        if item:
            tags.add(item)

record = json.loads(verify.read_text(encoding="utf-8"))
subreports = [Path(item).name for item in record.get("subreports", [])]
agents = " ".join(subreports).lower()

obligations = {
    "security": "security-auditor",
    "privacy": "security-auditor",
    "auth": "security-auditor",
    "test": "test-engineer",
    "tests": "test-engineer",
    "migration": "test-engineer",
    "refactor": "code-reviewer",
}

missing = []
for tag, required in obligations.items():
    if tag in tags and required not in agents:
        missing.append(f"{tag} requires {required}")

if missing:
    for item in missing:
        print(f"verify-tag-obligations: {item}", file=sys.stderr)
    sys.exit(1)

print(f"verify-tag-obligations: ok tags={','.join(sorted(tags)) or '<none>'}")
PY
