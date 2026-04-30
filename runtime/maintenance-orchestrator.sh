#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
root="."

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    -h|--help)
      printf 'maintenance-orchestrator.sh --root <path>\n'
      exit 0
      ;;
    *) printf 'maintenance-orchestrator: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

mkdir -p "$root/.bdc/events"
events="$root/.bdc/events/maintenance.jsonl"
started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

doctor_status=0
"$ROOT/runtime/doctor.sh" >/tmp/bdc-maintenance-doctor.out 2>/tmp/bdc-maintenance-doctor.err || doctor_status=$?
marker_status=0
"$ROOT/core/scripts/marker-cleanup.sh" --root "$root" >/tmp/bdc-maintenance-marker.out 2>/tmp/bdc-maintenance-marker.err || marker_status=$?

python3 - "$events" "$started" "$doctor_status" "$marker_status" <<'PY'
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

events = Path(sys.argv[1])
record = {
    "schema_version": 1,
    "type": "maintenance",
    "started_at": sys.argv[2],
    "ended_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
    "doctor_exit": int(sys.argv[3]),
    "marker_cleanup_exit": int(sys.argv[4]),
}
with events.open("a", encoding="utf-8") as fh:
    fh.write(json.dumps(record, sort_keys=True) + "\n")
if record["doctor_exit"] or record["marker_cleanup_exit"]:
    sys.exit(1)
print("maintenance-orchestrator: ok")
PY
