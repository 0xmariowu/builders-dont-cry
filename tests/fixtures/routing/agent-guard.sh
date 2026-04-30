#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

export BDC_HOME="$tmp/.bdc"
session_id="session-fixture-123456"
sub_dir="$BDC_HOME/sessions/$session_id/subagents"
mkdir -p "$sub_dir"
touch "$sub_dir/agent-a1.jsonl"

cat > "$tmp/spawn.json" <<JSON
{
  "session_id": "$session_id",
  "tool_input": {
    "model": "default",
    "description": "fixture worker",
    "subagent_type": "worker"
  }
}
JSON

bash "$ROOT/core/scripts/agent-routing-guard.sh" < "$tmp/spawn.json" > "$tmp/out.txt"
grep -q "Agent #2" "$tmp/out.txt"
test -f "$BDC_HOME/agent-spawn.log"
test -f "$BDC_HOME/routing-anomalies.jsonl"

printf 'agent-guard: ok\n'
