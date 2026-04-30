#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

required=(
  runtime/dispatcher.sh
  runtime/claude-code-hook.sh
  runtime/maintenance-orchestrator.sh
  core/scripts/block-destructive.sh
  core/scripts/protect-files.sh
  core/scripts/push-gate.sh
  core/scripts/install-claude-hooks.sh
  core/scripts/completion-claim-guard.sh
  core/scripts/pr-events-flush.sh
  core/scripts/pr-watch-auto-detect.sh
)

for rel in "${required[@]}"; do
  if [ ! -x "$ROOT/$rel" ]; then
    printf 'hook-health-check: missing executable %s\n' "$rel" >&2
    exit 1
  fi
done

"$ROOT/core/scripts/block-destructive.sh" --command "echo ok" >/dev/null
"$ROOT/core/scripts/protect-files.sh" --path "src/app.txt" >/dev/null

printf 'hook-health-check: ok\n'
