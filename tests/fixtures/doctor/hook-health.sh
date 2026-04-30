#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/.bdc/scripts"
cp -R "$ROOT/core/scripts/." "$tmp/.bdc/scripts/"
chmod +x "$tmp/.bdc/scripts/"*.sh

"$ROOT/bin/bdc" install-claude-hooks --settings "$tmp/.bdc/settings.json" --bdc-home "$tmp/.bdc" >/tmp/bdc-hook-health-install.out
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" hook-health >/tmp/bdc-hook-health.out 2>/tmp/bdc-hook-health.err
if grep -E "(post-edit-combined|push-gate|agent-routing-guard|bash-postuse-dispatcher|worktree-cleanup|orchestrator|session-resume-prompt|skill-trigger-hint|block-destructive).*not found" /tmp/bdc-hook-health.err; then
  cat /tmp/bdc-hook-health.err >&2
  exit 1
fi
BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" hook-health --self-test >/tmp/bdc-hook-health-self.out
grep -q "self-test OK" /tmp/bdc-hook-health-self.out

printf 'hook-health: ok\n'
