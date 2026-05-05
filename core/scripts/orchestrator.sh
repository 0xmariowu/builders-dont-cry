#!/bin/bash
# orchestrator.sh — SessionStart maintenance orchestrator
#
# Runs at every session start.
# Most sessions: push-marker cleanup (~10ms).
# Once per day: hook health check (~500ms).
#
# State file: ${BDC_HOME:-$HOME/.bdc}/scripts/.state.json

set -euo pipefail

SCRIPTS_DIR="${BDC_HOME:-$HOME/.bdc}/scripts"
STATE_FILE="$SCRIPTS_DIR/.state.json"
TODAY=$(date +%Y-%m-%d)

mkdir -p "$SCRIPTS_DIR"

# ── Read state ─────────────────────────────────────────────────────

read_state() {
  if [ -f "$STATE_FILE" ]; then
    cat "$STATE_FILE"
  else
    echo '{"last_health_check":""}'
  fi
}

write_state() {
  local health_check="$1"
  cat > "$STATE_FILE" <<EOF
{"last_health_check":"$health_check"}
EOF
}

STATE=$(read_state)
LAST_HEALTH=$(echo "$STATE" | grep -o '"last_health_check":"[^"]*"' | cut -d'"' -f4 || true)

# ── 1. Stale push-marker cleanup (every session, ~10ms) ───────────

cleanup_push_markers() {
  local project_dir
  project_dir=$(git rev-parse --show-toplevel 2>/dev/null || echo "")
  if [ -z "$project_dir" ]; then
    return 0
  fi

  local marker="$project_dir/.bdc/push-approved"
  if [ ! -f "$marker" ]; then
    return 0
  fi

  local marker_ts
  marker_ts=$(head -1 "$marker" 2>/dev/null | cut -d' ' -f1)
  if [ -z "$marker_ts" ]; then
    rm -f "$marker"
    echo "[Orchestrator] Removed legacy push-approved marker" >&2
    return 0
  fi

  local now
  now=$(date +%s)
  local age=$(( now - marker_ts ))
  if [ "$age" -gt 1800 ]; then
    rm -f "$marker"
    echo "[Orchestrator] Removed expired push-approved marker (age: ${age}s)" >&2
  fi
}

cleanup_push_markers

# ── 2. Session tracking + collision detection (~5ms) ──────────────

SESSION_DIR="${BDC_HOME:-$HOME/.bdc}/sessions"
mkdir -p "$SESSION_DIR"

# Store working tree path in session file (empty if not in git)
WORK_TREE=$(git rev-parse --show-toplevel 2>/dev/null || echo "")
if [ "$PPID" -gt 1 ]; then
  echo "$WORK_TREE" > "$SESSION_DIR/$PPID"
fi

ACTIVE=0
COLLISION=false
for f in "$SESSION_DIR"/*; do
  [ -f "$f" ] || continue
  pid=$(basename "$f")
  if kill -0 "$pid" 2>/dev/null; then
    ACTIVE=$((ACTIVE + 1))
    # Collision: another live session in the same working tree
    if [ "$pid" != "$PPID" ] && [ -n "$WORK_TREE" ]; then
      OTHER_TREE=$(cat "$f" 2>/dev/null || echo "")
      [ "$OTHER_TREE" = "$WORK_TREE" ] && COLLISION=true
    fi
  else
    rm -f "$f"
  fi
done
echo "[Sessions] $ACTIVE active"

# Signal collision only if we're in the main worktree (.git is a directory).
# If .git is a file, we're already in a linked worktree — no collision.
if [ "$COLLISION" = true ] && [ -n "$WORK_TREE" ] && [ -d "$WORK_TREE/.git" ]; then
  echo "[Sessions] COLLISION — another session active in $WORK_TREE"
fi

# ── 3. Active plan detection (~10ms) ─────────────────────────────

if git rev-parse --show-toplevel &>/dev/null; then
  PLAN_DIR="$(git rev-parse --show-toplevel)/.bdc/plans"
  if [ -d "$PLAN_DIR" ]; then
    LATEST_PLAN=$(ls -t "$PLAN_DIR"/*.md 2>/dev/null | grep -v INDEX.md | head -1 || true)
    [ -n "$LATEST_PLAN" ] && echo "[Plan] $(basename "$LATEST_PLAN")"
  fi
fi

# ── 4. Handoff detection (~5ms) ────────────────────────────────────

PROJECT_DIR=$(git rev-parse --show-toplevel 2>/dev/null || echo "")
HANDOFF=""
if [ -n "$PROJECT_DIR" ] && [ -f "$PROJECT_DIR/HANDOFF.md" ]; then
  HANDOFF="$PROJECT_DIR/HANDOFF.md"
elif [ -f "HANDOFF.md" ]; then
  HANDOFF="HANDOFF.md"
fi

if [ -n "$HANDOFF" ]; then
  BRANCH=$(git branch --show-current 2>/dev/null || echo "(no git)")
  echo "[Handoff] Found $(wc -l < "$HANDOFF" | tr -d ' ') lines — branch: $BRANCH"
fi

# ── 5. Handoff cleanup — remove sections for dead branches (~10ms) ─

if [ -n "$HANDOFF" ] && [ -n "$PROJECT_DIR" ]; then
  (
    # Subshell — failures here don't kill the rest of the script
    BRANCHES=$(cd "$PROJECT_DIR" && git branch --list 2>/dev/null | sed 's/^[* ]*//')
    TEMP_HANDOFF=$(mktemp) || exit 0
    SKIP=false
    while IFS= read -r line; do
      if echo "$line" | grep -qE '^## .+ \(updated '; then
        SECTION_BRANCH=$(echo "$line" | sed 's/^## \(.*\) (updated .*/\1/')
        if echo "$BRANCHES" | grep -qxF "$SECTION_BRANCH"; then
          SKIP=false
        else
          SKIP=true
          continue
        fi
      fi
      [ "$SKIP" = true ] && continue
      echo "$line" >> "$TEMP_HANDOFF"
    done < "$HANDOFF"
    if ! diff -q "$HANDOFF" "$TEMP_HANDOFF" >/dev/null 2>&1; then
      if grep -qE '^## ' "$TEMP_HANDOFF" 2>/dev/null; then
        mv "$TEMP_HANDOFF" "$HANDOFF"
        echo "[Handoff] Cleaned stale branch sections" >&2
      else
        rm -f "$HANDOFF" "$TEMP_HANDOFF"
        echo "[Handoff] All branches gone — removed HANDOFF.md" >&2
      fi
    else
      rm -f "$TEMP_HANDOFF"
    fi
  ) || true
fi

# ── 6. Hook health check (once per day, ~500ms) ───────────────────

if [ "$LAST_HEALTH" != "$TODAY" ]; then
  if [ -x "$SCRIPTS_DIR/hook-health-check.sh" ]; then
    bash "$SCRIPTS_DIR/hook-health-check.sh" || echo "[Orchestrator] hook-health-check.sh exited non-zero" >&2
  fi
  # ── 7. Script path verification ──────────────────────────────────

  SETTINGS="${BDC_HOME:-$HOME/.bdc}/settings.json"
  BDC_PARENT="$(cd "$(dirname "${BDC_HOME:-$HOME/.bdc}")" 2>/dev/null && pwd || true)"
  if [ -n "$BDC_PARENT" ] && [ -f "$BDC_PARENT/.claude/settings.json" ]; then
    SETTINGS="$BDC_PARENT/.claude/settings.json"
  fi
  if [ -f "$SETTINGS" ]; then
    for script in $(grep -oE '[a-zA-Z0-9_./$~-]*\.claude/scripts/[a-zA-Z0-9._-]+' "$SETTINGS" 2>/dev/null | sed "s|\\\$HOME|$HOME|g;s|~|$HOME|g" | sort -u); do
      if [ ! -f "$script" ]; then
        echo "[Orchestrator] WARNING: settings.json references missing script: $script" >&2
      fi
    done
  fi

  LAST_HEALTH="$TODAY"
fi

# ── 8. Save state
# ── 9. Save state ─────────────────────────────────────────────────

write_state "$LAST_HEALTH"
