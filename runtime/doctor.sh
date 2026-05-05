#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
status=0

check_file() {
  if [ -e "$ROOT/$1" ]; then
    printf 'ok   %s\n' "$1"
  else
    printf 'fail %s missing\n' "$1"
    status=1
  fi
}

printf 'BDC doctor\n'
printf 'root %s\n' "$ROOT"

check_file README.md
check_file bin/bdc
check_file runtime/release-check.sh
check_file core/kernel.md
check_file docs/capability-matrix.md

if command -v git >/dev/null 2>&1; then
  printf 'ok   git available\n'
else
  printf 'warn git missing\n'
fi

if command -v jq >/dev/null 2>&1; then
  printf 'ok   jq available\n'
else
  printf 'fail jq missing; install jq before using BDC runtime gates\n'
  status=1
fi

if command -v gh >/dev/null 2>&1; then
  printf 'ok   gh available\n'
else
  printf 'warn gh missing; watch-pr GitHub features degraded\n'
fi

printf 'mode quick-no-spend\n'
exit "$status"
