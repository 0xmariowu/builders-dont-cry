#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/project"
mkdir -p "$tmp/user_home"
HOME="$tmp/user_home" "$ROOT/core/scripts/install-launchd.sh" --dry-run >/tmp/bdc-pr-watch-service.out 2>/tmp/bdc-pr-watch-service.err
grep -q "DRY-RUN" /tmp/bdc-pr-watch-service.out
grep -q "com.builder.pr-watch-daemon" /tmp/bdc-pr-watch-service.out

python3 - "$ROOT/core/launchd/com.builder.pr-watch-daemon.plist" <<'PY'
import plistlib
import sys
from pathlib import Path

plist = plistlib.loads(Path(sys.argv[1]).read_bytes())
assert plist["Label"] == "com.builder.pr-watch-daemon"
assert plist["ProgramArguments"][0] == "/bin/bash"
assert "${BDC_HOME:-$HOME/.bdc}/scripts/pr-watch-daemon.sh" in plist["ProgramArguments"][2]
assert plist["KeepAlive"] is True
assert plist["RunAtLoad"] is True
PY

test ! -e "$tmp/user_home/Library/LaunchAgents/com.builder.pr-watch-daemon.plist"

printf 'pr-watch-service-install: ok\n'
