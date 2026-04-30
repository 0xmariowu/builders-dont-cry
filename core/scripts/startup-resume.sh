#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="."
human=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --human) human=1; shift ;;
    -h|--help)
      printf 'startup-resume.sh [--root <path>] [--human]\n'
      exit 0
      ;;
    *) printf 'startup-resume: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ "$human" = "1" ]; then
  "$ROOT/core/scripts/pickup.sh" --list --human --root "$root"
else
  "$ROOT/core/scripts/pickup.sh" --hint --ai --root "$root"
fi
