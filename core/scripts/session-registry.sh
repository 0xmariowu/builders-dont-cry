#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
session-registry.sh start --root <path> --session <id> [--allow-collision]
session-registry.sh end --root <path> --session <id>
session-registry.sh status --root <path>
USAGE
}

cmd="${1:-}"
shift || true
root="."
session=""
allow_collision=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --session) session="$2"; shift 2 ;;
    --allow-collision) allow_collision=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'session-registry: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$cmd" "$root" "$session" "$allow_collision" <<'PY'
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

cmd, root_arg, session, allow_raw = sys.argv[1:5]
allow_collision = allow_raw == "1"
root = Path(root_arg).resolve()

def fail(message: str, code: int = 1):
    print(f"session-registry: {message}", file=sys.stderr)
    sys.exit(code)

if cmd not in {"start", "end", "status"}:
    fail(f"unknown command: {cmd}", 3)
if not root.exists():
    fail(f"root does not exist: {root}", 3)
if cmd in {"start", "end"} and not re.match(r"^[A-Za-z0-9_.-]+$", session or ""):
    fail("--session must be a safe identifier", 3)

registry = root / ".bdc" / "state" / "sessions"
registry.mkdir(parents=True, exist_ok=True)
now = datetime.now(timezone.utc).replace(microsecond=0).isoformat()

def records():
    output = []
    for path in sorted(registry.glob("*.json")):
        try:
            output.append((path, json.loads(path.read_text(encoding="utf-8"))))
        except json.JSONDecodeError:
            continue
    return output

if cmd == "start":
    active = [data for _path, data in records() if data.get("status") == "active" and data.get("session") != session]
    if active and not allow_collision:
        names = ", ".join(str(item.get("session")) for item in active)
        fail(f"active session collision: {names}", 2)
    record = {
        "schema_version": 1,
        "session": session,
        "root": str(root),
        "pid": os.getpid(),
        "status": "active",
        "started_at": now,
        "updated_at": now,
    }
    (registry / f"{session}.json").write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"session-registry: started {session}")
elif cmd == "end":
    path = registry / f"{session}.json"
    if not path.exists():
        fail(f"session not found: {session}", 1)
    record = json.loads(path.read_text(encoding="utf-8"))
    record["status"] = "ended"
    record["ended_at"] = now
    record["updated_at"] = now
    path.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"session-registry: ended {session}")
else:
    active = [data for _path, data in records() if data.get("status") == "active"]
    print(f"session-registry: active={len(active)}")
    for item in active:
        print(f"- {item.get('session')} root={item.get('root')}")
PY
