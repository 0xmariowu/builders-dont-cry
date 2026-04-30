#!/usr/bin/env bash
set -euo pipefail

root="${1:-.}"
skills_dir="$root/core/skills"

if [ ! -d "$skills_dir" ]; then
  printf 'skill-delete-guard: missing core/skills\n' >&2
  exit 1
fi

required=(
  idea
  plan
  execute
  autoloop
  verify
  ship
  handoff
  pickup
  watch-pr
  health
  using-bdc
  skill-snapshot
  verification-before-completion
)
for skill in "${required[@]}"; do
  file="$skills_dir/$skill/SKILL.md"
  if [ ! -s "$file" ]; then
    printf 'skill-delete-guard: missing or empty %s\n' "$file" >&2
    exit 1
  fi
done

printf 'skill-delete-guard: ok\n'
