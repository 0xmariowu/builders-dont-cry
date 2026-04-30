#!/bin/bash
# agent-routing-guard.sh — PreToolUse hook for Agent tool (warn mode)
#
# Checks model routing rules before Agent spawns:
#   1. >=2 agents in session → should set model:"sonnet"
#   2. Logs all agent spawns to agent-spawn.log
#
# Mode: WARN only — outputs reminder, does NOT block.
# To switch to block mode: change exit 0 to exit 2 in the warn section.

INPUT=$(cat)
LOG="${BDC_HOME:-$HOME/.bdc}/agent-spawn.log"
ANOMALY_LOG="${BDC_HOME:-$HOME/.bdc}/routing-anomalies.jsonl"

# Parse input
MODEL=$(echo "$INPUT" | jq -r '.tool_input.model // "default"')
DESC=$(echo "$INPUT" | jq -r '.tool_input.description // "?"')
SUBTYPE=$(echo "$INPUT" | jq -r '.tool_input.subagent_type // "general-purpose"')
SESSION_ID=$(echo "$INPUT" | jq -r '.session_id // "unknown"')
SID_SHORT="${SESSION_ID:0:11}"
TS=$(date '+%Y-%m-%d %H:%M:%S')

# Count existing agents in this session's subagent dir
SESSION_DIR="${BDC_HOME:-$HOME/.bdc}/sessions"
SUB_DIR="$SESSION_DIR/$SESSION_ID/subagents"
AGENT_COUNT=0
if [ -d "$SUB_DIR" ]; then
  AGENT_COUNT=$(ls "$SUB_DIR"/agent-a*.jsonl 2>/dev/null | wc -l | tr -d ' ')
fi

# This spawn will be agent #(AGENT_COUNT+1)
NEXT_COUNT=$((AGENT_COUNT + 1))

# Log every spawn
echo "$TS  session=$SID_SHORT  #$NEXT_COUNT  model=$MODEL  type=$SUBTYPE  desc=$DESC" >> "$LOG"

# Rule: >=2 agents → should be sonnet (unless explicitly opus for good reason)
if [ "$NEXT_COUNT" -ge 2 ] && [ "$MODEL" = "default" ]; then
  MSG="[agent-routing-guard] Agent #$NEXT_COUNT ($DESC) has no model override. Rule: >=2 agents → model:\"sonnet\". Current count: $AGENT_COUNT existing + this one."
  echo "$MSG"
  # Log to anomaly JSONL
  echo "{\"ts\":\"$TS\",\"session\":\"$SID_SHORT\",\"flag\":\"WARN: agent #$NEXT_COUNT no model override\"}" >> "$ANOMALY_LOG"
fi

# Always pass (warn mode)
exit 0
