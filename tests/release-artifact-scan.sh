#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
private_denylist="${BDC_PRIVATE_DENYLIST:-}"

if [ -n "$private_denylist" ]; then
  if [ ! -f "$private_denylist" ]; then
    printf 'release-artifact-scan: BDC_PRIVATE_DENYLIST is not a file: %s\n' "$private_denylist" >&2
    exit 3
  fi
fi

run_release_check() {
  if [ -n "$private_denylist" ]; then
    "$ROOT/bin/bdc" release-check --private-denylist "$private_denylist" "$1" >/dev/null
  else
    "$ROOT/bin/bdc" release-check "$1" >/dev/null
  fi
}

run_history_scan() {
  if [ -n "$private_denylist" ]; then
    "$ROOT/tests/git-history-scan.sh" --repo "$1" --private-denylist "$private_denylist" >/dev/null
  else
    "$ROOT/tests/git-history-scan.sh" --repo "$1" >/dev/null
  fi
}

run_release_check "$ROOT"
"$ROOT/bin/bdc" build-dist --out "$tmp/dist" >/dev/null
run_release_check "$tmp/dist"

tar -C "$ROOT" \
  --exclude .git \
  --exclude .bdc \
  --exclude dist \
  -czf "$tmp/bdc.tar.gz" .
mkdir "$tmp/archive"
tar -xzf "$tmp/bdc.tar.gz" -C "$tmp/archive"
run_release_check "$tmp/archive"

release_repo="$tmp/release-repo"
mkdir "$release_repo"
tar -xzf "$tmp/bdc.tar.gz" -C "$release_repo"
git -C "$release_repo" init >/dev/null
git -C "$release_repo" config user.email "bdc@example.com"
git -C "$release_repo" config user.name "BDC Release Test"
git -C "$release_repo" add .
git -C "$release_repo" commit -m "Initial public release" >/dev/null
run_history_scan "$release_repo"

printf 'release-artifact-scan: ok\n'
