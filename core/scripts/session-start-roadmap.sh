#!/usr/bin/env bash
set -uo pipefail

goal=""
if [ -f "$PWD/PROJECT_GOAL.md" ]; then
  phase=$(awk '
    /^## current_phase$/ { in_phase=1; next }
    /^## / && in_phase { exit }
    in_phase && NF { print; exit }
  ' "$PWD/PROJECT_GOAL.md" 2>/dev/null || true)
  if [ -n "$phase" ]; then
    goal=" Goal phase: ${phase}"
  else
    goal=" PROJECT_GOAL.md present."
  fi
fi

printf '🧭 BDC map: /idea → /plan → /execute → /verify → /ship. Escape hatch: 别走流程 / 直接做 / 简单点 / 不走地图.%s\n' "$goal"
