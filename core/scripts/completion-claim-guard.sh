#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
completion-claim-guard.sh --root <path> --claim <text> [--max-age-seconds <n>]
USAGE
}

root="."
claim=""
max_age=86400

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --claim) claim="$2"; shift 2 ;;
    --max-age-seconds) max_age="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'completion-claim-guard: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$claim" ] && [ ! -t 0 ]; then
  claim="$(cat)"
fi

python3 - "$root" "$claim" "$max_age" <<'PY'
import json
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

root = Path(sys.argv[1]).resolve()
claim = sys.argv[2]
max_age = int(sys.argv[3])

completion = re.search(
    r"\b(done|complete|completed|fixed|finished|ready|shipped|implemented)\b|完成|搞定|修好了|可以发布",
    claim.lower(),
)
if not completion:
    print("completion-claim-guard: ok no completion claim")
    sys.exit(0)

head = subprocess.run(
    ["git", "-C", str(root), "rev-parse", "--short", "HEAD"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
)
current_head = head.stdout.strip() if head.returncode == 0 else "no-git"
evidence = root / ".bdc" / "evidence" / "evidence.jsonl"
if not evidence.exists():
    print("completion-claim-guard: completion claim requires evidence", file=sys.stderr)
    sys.exit(1)

now = datetime.now(timezone.utc)
fresh = None
for raw in evidence.read_text(encoding="utf-8").splitlines():
    if not raw.strip():
        continue
    try:
        record = json.loads(raw)
    except json.JSONDecodeError:
        continue
    if record.get("exit_code") != 0:
        continue
    if record.get("git_head") != current_head:
        continue
    ts_raw = record.get("timestamp")
    if not isinstance(ts_raw, str):
        continue
    try:
        ts = datetime.fromisoformat(ts_raw.replace("Z", "+00:00"))
    except ValueError:
        continue
    if ts.tzinfo is None:
        ts = ts.replace(tzinfo=timezone.utc)
    age = (now - ts).total_seconds()
    if 0 <= age <= max_age:
        fresh = record

if not fresh:
    print("completion-claim-guard: completion claim requires fresh passing evidence at current HEAD", file=sys.stderr)
    sys.exit(1)

print(f"completion-claim-guard: ok evidence={fresh.get('step_id', '<unknown>')}")
PY
