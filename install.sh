#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
target="auto"
scope="project"
dry_run=0
link_global=0
confirm_user=0
install_claude_hooks=1

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target) target="$2"; shift 2 ;;
    --scope) scope="$2"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    --link) link_global=1; shift ;;
    --no-link) link_global=0; shift ;;
    --confirm-user) confirm_user=1; shift ;;
    --no-claude-hooks) install_claude_hooks=0; shift ;;
    *) printf 'install.sh: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

printf 'BDC install\n'
printf 'root=%s target=%s scope=%s dry_run=%s\n' "$ROOT" "$target" "$scope" "$dry_run"

if [ "$scope" != "project" ] && [ "$scope" != "user" ]; then
  printf 'install.sh: --scope must be project or user\n' >&2
  exit 3
fi

if [ "$scope" = "user" ] && [ "$dry_run" = "0" ] && [ "$confirm_user" = "0" ]; then
  printf 'install.sh: user scope requires --dry-run first, then --confirm-user\n' >&2
  exit 2
fi

if [ "$scope" = "user" ]; then
  link_global=1
fi

if [ "$dry_run" = "1" ]; then
  printf 'dry-run: would create .bdc runtime directories'
  if [ "$install_claude_hooks" = "1" ]; then
    printf ', install Claude Code project hooks'
  fi
  if [ "$scope" = "user" ] || [ "$link_global" = "1" ]; then
    printf ' and a ~/.local/bin/bdc symlink'
  fi
  printf '\n'
  exit 0
fi

mkdir -p .bdc/bin .bdc/plans .bdc/handoffs .bdc/evidence .bdc/events .bdc/state

if [ ! -e .bdc/config.yaml ]; then
  cat > .bdc/config.yaml <<'YAML'
schema_version: 1
product: builders-dont-cry
runtime: project
YAML
fi

if [ ! -e .bdc/bin/bdc ]; then
  ln -s "$ROOT/bin/bdc" .bdc/bin/bdc
fi

if [ "$link_global" = "1" ]; then
  mkdir -p "$HOME/.local/bin"
  if [ -e "$HOME/.local/bin/bdc" ] && [ "$(readlink "$HOME/.local/bin/bdc" 2>/dev/null || true)" != "$ROOT/bin/bdc" ]; then
    printf 'install.sh: existing non-BDC bdc command found at ~/.local/bin/bdc\n' >&2
    exit 2
  fi
  ln -sf "$ROOT/bin/bdc" "$HOME/.local/bin/bdc"
fi

"$ROOT/core/scripts/install-projections.sh" "."

if [ "$install_claude_hooks" = "1" ]; then
  if [ "$scope" = "user" ]; then
    "$ROOT/core/scripts/install-claude-hooks.sh" --settings "$HOME/.claude/settings.json" --bdc-root "$ROOT"
  else
    "$ROOT/core/scripts/install-claude-hooks.sh" --settings ".claude/settings.json" --bdc-root "$ROOT"
  fi
fi

printf 'install.sh: installed project runtime\n'
