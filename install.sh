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

if [ "$scope" = "user" ]; then
  runtime_home="$HOME/.bdc"
else
  runtime_home="$(pwd)/.bdc"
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

mkdir -p "$runtime_home/bin" "$runtime_home/plans" "$runtime_home/handoff" \
  "$runtime_home/handoffs" "$runtime_home/evidence" "$runtime_home/events" \
  "$runtime_home/state" "$runtime_home/sessions" "$runtime_home/watch-pr-state"

if [ ! -e "$runtime_home/config.yaml" ]; then
  cat > "$runtime_home/config.yaml" <<'YAML'
schema_version: 1
product: builders-dont-cry
runtime: project
YAML
fi

copy_managed_dir() {
  local src="$1"
  local dest="$2"
  mkdir -p "$dest"
  if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete "$src"/ "$dest"/
  else
    rm -rf "$dest"
    mkdir -p "$dest"
    cp -R "$src"/. "$dest"/
  fi
}

copy_managed_dir "$ROOT/core/scripts" "$runtime_home/scripts"
copy_managed_dir "$ROOT/core/standards" "$runtime_home/standards"
copy_managed_dir "$ROOT/core/skills" "$runtime_home/skills"
copy_managed_dir "$ROOT/core/agents" "$runtime_home/agents"

if [ ! -e "$runtime_home/bin/bdc" ]; then
  ln -s "$ROOT/bin/bdc" "$runtime_home/bin/bdc"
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
    "$ROOT/core/scripts/install-claude-hooks.sh" --settings "$HOME/.claude/settings.json" --bdc-root "$ROOT" --bdc-home "$runtime_home"
  else
    "$ROOT/core/scripts/install-claude-hooks.sh" --settings ".claude/settings.json" --bdc-root "$ROOT" --bdc-home "$runtime_home"
  fi
fi

printf 'install.sh: installed project runtime at %s\n' "$runtime_home"
