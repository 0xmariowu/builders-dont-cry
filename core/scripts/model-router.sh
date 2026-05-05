#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
model-router.sh --role <role> --host <claude-code|codex|cursor> [--config <path>]
USAGE
}

role=""
host=""
config=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --role) role="$2"; shift 2 ;;
    --host) host="$2"; shift 2 ;;
    --config) config="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'model-router: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$role" ] || [ -z "$host" ]; then
  usage >&2
  exit 3
fi

python3 - "$role" "$host" "$config" <<'PY'
import json
import re
import sys
from pathlib import Path

role, host, config = sys.argv[1:4]
roles = {
    "orchestration": {
        "model": "opus-4.7",
        "display_model": "Opus 4.7 xhigh",
        "family": "anthropic",
        "effort": "xhigh",
        "invocation": "current host session",
    },
    "review": {
        "model": "opus-4.7",
        "display_model": "Opus 4.7 xhigh",
        "family": "anthropic",
        "effort": "xhigh",
        "invocation": "current session or review agent",
    },
    "coding": {
        "model": "gpt-5.5",
        "display_model": "Codex GPT-5.5",
        "family": "openai-codex",
        "effort": "xhigh",
        "invocation": "codex exec -m gpt-5.5 -c model_reasoning_effort=xhigh",
    },
    "chore": {
        "model": "gpt-5.3-codex-spark",
        "display_model": "Codex Spark xhigh",
        "family": "openai-codex",
        "effort": "xhigh",
        "invocation": "codex exec",
    },
    "docs": {
        "model": "gpt-5.3-codex-spark",
        "display_model": "Codex Spark xhigh",
        "family": "openai-codex",
        "effort": "xhigh",
        "invocation": "codex exec",
    },
    "research": {
        "model": "sonnet-4.6",
        "display_model": "Sonnet 4.6",
        "family": "anthropic",
        "effort": "host-default",
        "invocation": "Agent tool model: sonnet or codex exec",
    },
    "batch": {
        "model": "qwen3-coder-next",
        "display_model": "Qwen3-Coder-Next local",
        "family": "qwen-local",
        "effort": "local",
        "invocation": "mcp__lmstudio__generate with json_schema",
    },
}

host_executor = {
    "claude-code": {
        "orchestration": "current-claude-code-session",
        "review": "current-claude-code-session-or-review-agent",
        "research": "claude-code-agent-sonnet",
    },
    "codex": {
        "orchestration": "codex-current-session",
        "review": "codex-review",
        "research": "codex-exec-or-read-only-agent",
    },
    "cursor": {
        "orchestration": "cursor-cli-fallback",
        "review": "cursor-cli-fallback",
        "research": "cursor-cli-fallback",
    },
}

overrides = {}
if config:
    path = Path(config)
    if path.exists():
        for raw in path.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            match = re.match(r"([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+):\s*(.+)$", line)
            if match:
                overrides[(match.group(1), match.group(2))] = match.group(3).strip()

if host not in host_executor:
    print(f"model-router: unsupported host: {host}", file=sys.stderr)
    sys.exit(2)
if role not in roles:
    print(f"model-router: unsupported role: {role}", file=sys.stderr)
    sys.exit(2)

role_spec = roles[role]
default_executor = host_executor[host].get(role)
if not default_executor:
    if host == "codex" and role in {"coding", "chore", "docs"}:
        default_executor = role_spec["invocation"]
    elif host == "claude-code" and role in {"coding", "chore", "docs"}:
        default_executor = role_spec["invocation"]
    elif host == "cursor":
        default_executor = "cursor-cli-fallback"
    else:
        default_executor = host_executor[host]["orchestration"]

executor = overrides.get((host, role)) or default_executor
source = "config" if (host, role) in overrides else "default"
print(json.dumps({
    "schema_version": 1,
    "host": host,
    "role": role,
    "executor": executor,
    "model": role_spec["model"],
    "display_model": role_spec["display_model"],
    "family": role_spec["family"],
    "effort": role_spec["effort"],
    "invocation": role_spec["invocation"],
    "source": source,
}, sort_keys=True))
PY
