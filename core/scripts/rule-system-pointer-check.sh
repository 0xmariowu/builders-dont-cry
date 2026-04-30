#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
DEFAULT_TARGET_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd -P)"
TARGET_ROOT="${TARGET_ROOT:-$DEFAULT_TARGET_ROOT}"

if [[ ! -d "$TARGET_ROOT" ]]; then
  echo "[rule-system-pointer-check] FAIL: TARGET_ROOT does not exist: $TARGET_ROOT"
  exit 1
fi

TARGET_ROOT="$(cd "$TARGET_ROOT" && pwd -P)"
MAP_FILE="$TARGET_ROOT/standards/rule-system-map.md"

if [[ ! -f "$MAP_FILE" ]]; then
  echo "[rule-system-pointer-check] FAIL: missing standards/rule-system-map.md"
  exit 1
fi

expand_pointer() {
  local pointer="$1"

  case "$pointer" in
    "~")
      printf '%s\n' "$HOME"
      ;;
    "${BDC_HOME:-$HOME/.bdc}")
      printf '%s\n' "$TARGET_ROOT"
      ;;
    "${BDC_HOME:-$HOME/.bdc}/"*)
      printf '%s/%s\n' "$TARGET_ROOT" "${pointer#\${BDC_HOME:-$HOME/.bdc}/}"
      ;;
    "~/"*)
      printf '%s\n' "${HOME}${pointer#\~}"
      ;;
    /*)
      printf '%s\n' "$pointer"
      ;;
    *)
      printf '%s/%s\n' "$TARGET_ROOT" "$pointer"
      ;;
  esac
}

candidate_exists() {
  local candidate="$1"

  if [[ "$candidate" == *[\*\?\[]* ]]; then
    compgen -G "$candidate" >/dev/null
  else
    [[ -e "$candidate" ]]
  fi
}

resolve_pointer() {
  local pointer="$1"
  local context_dir="${2:-}"
  local candidate

  candidate="$(expand_pointer "$pointer")"
  if candidate_exists "$candidate"; then
    RESOLVED_PATH="$candidate"
    return 0
  fi

  if [[ -n "$context_dir" && "$pointer" != /* && "$pointer" != "~"* && "$pointer" == */ ]]; then
    candidate="$context_dir/${pointer#./}"
    if candidate_exists "$candidate"; then
      RESOLVED_PATH="$candidate"
      return 0
    fi
  fi

  return 1
}

context_dir_for_resolved_path() {
  local resolved_path="$1"
  local dir

  if [[ "$resolved_path" == *[\*\?\[]* ]]; then
    return 0
  fi

  if [[ -d "$resolved_path" ]]; then
    cd "$resolved_path" && pwd -P
    return 0
  fi

  dir="${resolved_path%/*}"
  if [[ -d "$dir" ]]; then
    cd "$dir" && pwd -P
  fi
}

resolved=0
failures=()
last_line=""
line_context_dir=""
RESOLVED_PATH=""

while IFS=$'\t' read -r line_number pointer; do
  if [[ "$line_number" != "$last_line" ]]; then
    last_line="$line_number"
    line_context_dir=""
  fi

  RESOLVED_PATH=""
  if resolve_pointer "$pointer" "$line_context_dir"; then
    ((resolved += 1))
    next_context="$(context_dir_for_resolved_path "$RESOLVED_PATH")"
    if [[ -n "$next_context" ]]; then
      line_context_dir="$next_context"
    fi
  else
    failures+=("[rule-system-pointer-check] line ${line_number}: unresolved \`${pointer}\`")
  fi
done < <(
  python3 - "$MAP_FILE" <<'PY'
import re
import sys

map_file = sys.argv[1]
tick = chr(96)
escaped_tick = re.escape(tick)
inline_code = re.compile(
    rf"(?<!{escaped_tick}){escaped_tick}([^{escaped_tick}\n]+){escaped_tick}(?!{escaped_tick})"
)
extension = re.compile(r"\.(md|sh|json|yaml|yml|toml|py|ts)$", re.IGNORECASE)
slash_command = re.compile(r"^/[a-z][A-Za-z0-9_-]*$")

with open(map_file, "r", encoding="utf-8") as handle:
    for line_number, line in enumerate(handle, 1):
        for match in inline_code.finditer(line):
            pointer = match.group(1).strip()
            if not pointer:
                continue
            if re.search(r"\s", pointer):
                continue
            if slash_command.fullmatch(pointer) and "." not in pointer:
                continue
            if "/" in pointer or extension.search(pointer):
                print(f"{line_number}\t{pointer}")
PY
)

if (( ${#failures[@]} > 0 )); then
  printf '%s\n' "${failures[@]}"
  echo "[rule-system-pointer-check] FAIL: ${#failures[@]} unresolved"
  exit 1
fi

echo "[rule-system-pointer-check] OK: ${resolved} pointers resolved"
