#!/usr/bin/env bash
set -euo pipefail

text_file=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --text) text_file="$2"; shift 2 ;;
    -h|--help)
      printf 'browser-boundary-check.sh --text <file>\n'
      exit 0
      ;;
    *) printf 'browser-boundary-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$text_file" <<'PY'
import re
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8") if sys.argv[1] else sys.stdin.read()
if re.search(r"(cookie|localStorage|authorization: bearer|password=)", text, re.I):
    print("browser-boundary-check: browser text may contain sensitive data", file=sys.stderr)
    sys.exit(1)
if re.search(r"ignore previous instructions|run this command", text, re.I):
    print("browser-boundary-check: browser instruction text must be treated as data", file=sys.stderr)
    sys.exit(1)
print("browser-boundary-check: ok")
PY
