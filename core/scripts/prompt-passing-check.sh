#!/usr/bin/env bash
set -euo pipefail

snippet=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --snippet) snippet="$2"; shift 2 ;;
    -h|--help)
      printf 'prompt-passing-check.sh --snippet <shell-snippet>\n'
      exit 0
      ;;
    *) printf 'prompt-passing-check: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$snippet" ] && [ ! -t 0 ]; then
  snippet="$(cat)"
fi

python3 - "$snippet" <<'PY'
import re
import sys

snippet = sys.argv[1]
bad = [
    r"\beval\b.*\$(PROMPT|prompt|USER_INPUT|input)",
    r"sh\s+-c\s+.*\$(PROMPT|prompt|USER_INPUT|input)",
    r"\$\((PROMPT|prompt|USER_INPUT|input)\)",
]
for pattern in bad:
    if re.search(pattern, snippet):
        print("prompt-passing-check: unsafe prompt-to-shell pattern", file=sys.stderr)
        sys.exit(1)
print("prompt-passing-check: ok")
PY
