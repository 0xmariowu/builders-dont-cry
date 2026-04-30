#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/project"
HOME="$tmp/home" "$ROOT/bin/bdc" pr-watch-service install --root "$tmp/project" --interval 10 >/tmp/bdc-pr-watch-service.plist 2>/tmp/bdc-pr-watch-service.err
grep -q "dry-run" /tmp/bdc-pr-watch-service.err

python3 - /tmp/bdc-pr-watch-service.plist "$ROOT" "$tmp/project" <<'PY'
import plistlib
import sys
from pathlib import Path

plist = plistlib.loads(Path(sys.argv[1]).read_bytes())
root = Path(sys.argv[2]).resolve()
project = Path(sys.argv[3]).resolve()
assert plist["ProgramArguments"][0] == str(root / "bin/bdc")
assert "--root" in plist["ProgramArguments"]
assert str(project) in plist["ProgramArguments"]
assert "--auto-remediate" in plist["ProgramArguments"]
assert "--dry-run" in plist["ProgramArguments"]
assert plist["WorkingDirectory"] == str(project)
PY

if HOME="$tmp/home" "$ROOT/bin/bdc" pr-watch-service install --root "$tmp/project" --apply >/tmp/bdc-pr-watch-service-apply.out 2>/tmp/bdc-pr-watch-service-apply.err; then
  printf 'service-install: install apply should require --confirm-user\n' >&2
  exit 1
fi
grep -q "requires --apply --confirm-user" /tmp/bdc-pr-watch-service-apply.err

printf 'pr-watch-service-install: ok\n'
