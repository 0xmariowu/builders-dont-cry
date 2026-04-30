#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="."
repo=""
pr=""
reason="auto-register"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --repo) repo="$2"; shift 2 ;;
    --pr) pr="$2"; shift 2 ;;
    --reason) reason="$2"; shift 2 ;;
    -h|--help)
      printf 'pr-auto-register.sh --repo <owner/name> --pr <n> [--root <path>]\n'
      exit 0
      ;;
    *) printf 'pr-auto-register: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$repo" ] || [ -z "$pr" ]; then
  printf 'pr-auto-register: --repo and --pr are required\n' >&2
  exit 3
fi

"$ROOT/core/scripts/watch-pr.sh" register "$repo" "$pr" --reason "$reason" --root "$root"
