#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dry_run=0
allow_dirty=0

usage() {
  cat <<'USAGE'
update.sh [--dry-run] [--allow-dirty]

Update the BDC source checkout with a fast-forward-only git pull.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --allow-dirty) allow_dirty=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'update.sh: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  printf 'BDC update: %s is not a git checkout\n' "$ROOT" >&2
  exit 3
fi

if ! git -C "$ROOT" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
  printf 'BDC update: no upstream branch configured for this checkout\n' >&2
  exit 2
fi

if [ "$allow_dirty" = "0" ] && [ -n "$(git -C "$ROOT" status --porcelain)" ]; then
  printf 'BDC update: working tree is not clean; commit, stash, or rerun with --allow-dirty\n' >&2
  exit 2
fi

if [ "$dry_run" = "1" ]; then
  git -C "$ROOT" fetch --dry-run
  printf 'BDC update: dry-run ok\n'
  exit 0
fi

git -C "$ROOT" pull --ff-only
printf 'BDC update: ok\n'
