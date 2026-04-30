#!/usr/bin/env bash
set -euo pipefail

root="."
risk="medium"
type="operation"
command=""
approved=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --risk) risk="$2"; shift 2 ;;
    --type) type="$2"; shift 2 ;;
    --command) command="$2"; shift 2 ;;
    --approved) approved=1; shift ;;
    -h|--help)
      printf 'operation-log.sh --root <path> --risk <low|medium|high|critical> --command <cmd> [--approved]\n'
      exit 0
      ;;
    *) printf 'operation-log: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$root" "$risk" "$type" "$command" "$approved" <<'PY'
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

root, risk, kind, command, approved_raw = sys.argv[1:6]
if risk not in {"low", "medium", "high", "critical"}:
    print("operation-log: invalid risk", file=sys.stderr)
    sys.exit(3)
path = Path(root).resolve() / ".bdc" / "events" / "operations.jsonl"
path.parent.mkdir(parents=True, exist_ok=True)
record = {
    "schema_version": 1,
    "type": kind,
    "risk": risk,
    "command": command,
    "approved": approved_raw == "1",
    "created_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
}
with path.open("a", encoding="utf-8") as fh:
    fh.write(json.dumps(record, sort_keys=True) + "\n")
print(path)
PY
