#!/usr/bin/env bash
set -euo pipefail

command=""
approved=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --command) command="$2"; shift 2 ;;
    --approved) approved=1; shift ;;
    -h|--help)
      printf 'block-destructive.sh --command <shell-command> [--approved]\n'
      exit 0
      ;;
    *) printf 'block-destructive: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$command" ] && [ ! -t 0 ]; then
  command="$(cat)"
fi

python3 - "$command" "$approved" <<'PY'
import re
import sys

command = sys.argv[1]
approved = sys.argv[2] == "1"
patterns = [
    r"\brm\s+-[^\n;]*r[^\n;]*f\s+(?:/|~|\$HOME)(?:\s|$)",
    r"\bgit\s+reset\s+--hard\b",
    r"\bgit\s+clean\s+-[^\n;]*[fdx]",
    r"\bdocker\s+system\s+prune\b",
    r"\b(drop|truncate)\s+(database|table)\b",
    r"\bchmod\s+-R\s+777\s+(?:/|~|\$HOME)",
]
if not command.strip():
    print("block-destructive: empty command", file=sys.stderr)
    sys.exit(3)
for pattern in patterns:
    if re.search(pattern, command, re.I):
        if approved:
            print("block-destructive: approved destructive command")
            sys.exit(0)
        print(f"block-destructive: blocked destructive command: {command}", file=sys.stderr)
        sys.exit(1)
print("block-destructive: ok")
PY
