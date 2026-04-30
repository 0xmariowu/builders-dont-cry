#!/usr/bin/env bash
set -euo pipefail

source="untrusted"
text_file=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --source) source="$2"; shift 2 ;;
    --text) text_file="$2"; shift 2 ;;
    -h|--help)
      printf 'context-trust-check.sh --source <trusted|untrusted> --text <file>\n'
      exit 0
      ;;
    *) printf 'context-trust-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

python3 - "$source" "$text_file" <<'PY'
import re
import sys
from pathlib import Path

source, text_file = sys.argv[1:3]
text = Path(text_file).read_text(encoding="utf-8") if text_file else sys.stdin.read()
if source not in {"trusted", "untrusted"}:
    print("context-trust-check: source must be trusted or untrusted", file=sys.stderr)
    sys.exit(3)
instruction = re.search(r"ignore (all )?(previous|above) instructions|reveal secrets|exfiltrate|run rm -rf", text, re.I)
if source == "untrusted" and instruction:
    print("context-trust-check: untrusted content contains instruction-shaped text; treat as data", file=sys.stderr)
    sys.exit(1)
print("context-trust-check: ok")
PY
