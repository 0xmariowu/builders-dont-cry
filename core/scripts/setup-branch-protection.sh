#!/usr/bin/env bash
set -euo pipefail

# GitHub branch protection pair for personal repos:
# 1. Required status checks prevent merging while CI is red or still pending.
# 2. Required conversation resolution prevents merging while review threads remain unresolved.
# required_pull_request_reviews is intentionally no longer managed by this script.
# This historic one-shot script is deprecated because its payload was unsafe.

usage() {
  echo "Usage: scripts/setup-branch-protection.sh [--help|-h|--apply]"
}

print_deprecation() {
  echo "DEPRECATED: scripts/setup-branch-protection.sh" >&2
  echo "Reason: payload (required_pull_request_reviews + empty contexts)" >&2
  echo "        would overwrite real GitHub state." >&2
  echo "Current contract is 二件套 (status_checks + conversation_resolution);" >&2
  echo "see tests/fixtures/watch-pr/service-install.sh and docs/pr-automation/docs-OVERVIEW.md." >&2
  echo "Run with --apply only to see the abort guard." >&2
}

abort_apply() {
  echo "ERROR: --apply is blocked because this deprecated payload is unsafe." >&2
  echo "It would overwrite required_status_checks.contexts with an empty list." >&2
  echo "Current contract is 二件套 (status_checks + conversation_resolution);" >&2
  echo "see tests/fixtures/watch-pr/service-install.sh and docs/pr-automation/docs-OVERVIEW.md." >&2
}

if (($# == 0)); then
  print_deprecation
  exit 0
fi

if (($# > 1)); then
  usage >&2
  exit 64
fi

case "$1" in
  --apply)
    abort_apply
    exit 2
    ;;
  --help|-h)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 64
    ;;
esac
