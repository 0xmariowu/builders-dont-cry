#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
event="${1:-}"
phase="${2:-}"

payload="$(mktemp)"
trap 'rm -f "$payload"' EXIT
if [ ! -t 0 ]; then
  cat > "$payload"
else
  : > "$payload"
fi

json_value() {
  local key="$1"
  python3 - "$payload" "$key" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
key = sys.argv[2]
raw = path.read_text(encoding="utf-8")
try:
    data = json.loads(raw) if raw.strip() else {}
except Exception:
    data = {}

def dig(obj, dotted):
    cur = obj
    for part in dotted.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return ""
        cur = cur[part]
    if isinstance(cur, (str, int, float)):
        return str(cur)
    return ""

paths = {
    "command": [
        "tool_input.command",
        "tool_input.commands",
        "input.command",
        "command",
    ],
    "path": [
        "tool_input.file_path",
        "tool_input.path",
        "tool_input.notebook_path",
        "file_path",
        "path",
    ],
    "prompt": [
        "prompt",
        "user_prompt",
        "input.prompt",
        "tool_input.prompt",
    ],
    "output": [
        "tool_response.output",
        "response.output",
        "output",
    ],
    "session": [
        "session_id",
        "session.id",
    ],
}

for candidate in paths.get(key, []):
    value = dig(data, candidate)
    if value:
        print(value)
        break
PY
}

git_root() {
  git rev-parse --show-toplevel 2>/dev/null || pwd
}

root="$(git_root)"
session="$(json_value session)"
command="$(json_value command)"
path="$(json_value path)"
prompt="$(json_value prompt)"
output="$(json_value output)"

case "$event:$phase" in
  pre-tool-use:bash)
    if [ -n "$command" ]; then
      "$ROOT/core/scripts/block-destructive.sh" --command "$command"
    fi
    ;;
  pre-tool-use:publish)
    if [ -n "$command" ]; then
      "$ROOT/core/scripts/block-destructive.sh" --command "$command"
    fi
    "$ROOT/core/scripts/push-gate.sh" --root "$root"
    ;;
  pre-tool-use:agent)
    route="$root/.bdc/state/agent-route.json"
    if [ -f "$route" ]; then
      "$ROOT/core/scripts/agent-routing-guard.sh" "$route"
    fi
    ;;
  post-tool-use:edit)
    if [ -n "$path" ]; then
      "$ROOT/core/scripts/protect-files.sh" --path "$path"
    fi
    "$ROOT/core/scripts/post-edit-quality-gate.sh" --root "$root"
    ;;
  post-tool-use:bash)
    if [ -n "$command" ]; then
      "$ROOT/core/scripts/operation-log.sh" --root "$root" --risk medium --type bash --command "$command" >/dev/null
      "$ROOT/core/scripts/pr-watch-auto-detect.sh" --root "$root" --command "$command" --output "$output" || true
    fi
    ;;
  pre-compact:)
    printf '[PreCompact] BDC: if this session changed state, run /handoff or `bdc handoff write --topic <topic>` before compaction.\n'
    ;;
  session-start:)
    "$ROOT/runtime/dispatcher.sh" session-start --root "$root" --session "${session:-unknown}" || true
    ;;
  session-end:)
    "$ROOT/runtime/dispatcher.sh" session-end --root "$root" --session "${session:-unknown}" || true
    ;;
  user-prompt-submit:)
    "$ROOT/core/scripts/pr-events-flush.sh" --root "$root" || true
    if [ -n "$prompt" ]; then
      "$ROOT/core/scripts/skill-trigger-hint.sh" "$prompt" || true
    fi
    ;;
  *)
    printf 'claude-code-hook: unknown hook route: %s %s\n' "$event" "$phase" >&2
    exit 3
    ;;
esac
