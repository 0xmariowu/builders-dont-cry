#!/usr/bin/env bash
set -euo pipefail

events=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --events) events="$2"; shift 2 ;;
    -h|--help)
      printf 'three-strike-detector.sh --events <jsonl>\n'
      exit 0
      ;;
    *) printf 'three-strike-detector: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$events" <<'PY'
import json
import sys
from collections import Counter
from pathlib import Path

path = Path(sys.argv[1])
counts = Counter()
for raw in path.read_text(encoding="utf-8").splitlines():
    if not raw.strip():
        continue
    record = json.loads(raw)
    if record.get("status") == "failed":
        signature = record.get("signature") or record.get("command") or record.get("type") or "unknown"
        counts[signature] += 1
for signature, count in counts.items():
    if count >= 3:
        print(f"three-strike-detector: stop repeated failure: {signature}", file=sys.stderr)
        sys.exit(1)
print("three-strike-detector: ok")
PY
