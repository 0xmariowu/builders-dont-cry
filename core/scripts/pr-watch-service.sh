#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cmd="${1:-status}"
shift || true

usage() {
  cat <<'USAGE'
pr-watch-service.sh start [--root <path>] [--interval <sec>]
pr-watch-service.sh stop [--root <path>]
pr-watch-service.sh status [--root <path>]
pr-watch-service.sh install [--root <path>] [--interval <sec>] [--apply --confirm-user]
pr-watch-service.sh uninstall [--root <path>] [--apply --confirm-user]
USAGE
}

case "$cmd" in
  start)
    exec "$ROOT/core/scripts/watch-pr.sh" ensure-daemon "$@"
    ;;
  stop)
    exec "$ROOT/core/scripts/watch-pr.sh" stop-daemon "$@"
    ;;
  status)
    exec "$ROOT/core/scripts/watch-pr.sh" status "$@"
    ;;
  install|uninstall)
    root="."
    interval="30"
    apply=0
    confirm=0
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --root) root="$2"; shift 2 ;;
        --interval) interval="$2"; shift 2 ;;
        --apply) apply=1; shift ;;
        --confirm-user) confirm=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'pr-watch-service: unknown arg: %s\n' "$1" >&2; exit 3 ;;
      esac
    done
    python3 - "$cmd" "$ROOT" "$root" "$interval" "$apply" "$confirm" <<'PY'
import hashlib
import plistlib
import subprocess
import sys
from pathlib import Path

cmd, bdc_root_raw, root_raw, interval_raw, apply_raw, confirm_raw = sys.argv[1:7]
bdc_root = Path(bdc_root_raw).resolve()
root = Path(root_raw).resolve()
interval = int(interval_raw)
apply = apply_raw == "1"
confirm = confirm_raw == "1"

if interval < 5:
    print("pr-watch-service: --interval must be >= 5", file=sys.stderr)
    sys.exit(3)
if not root.exists():
    print(f"pr-watch-service: root does not exist: {root}", file=sys.stderr)
    sys.exit(3)

digest = hashlib.sha1(str(root).encode("utf-8")).hexdigest()[:10]
label = f"com.builders-dont-cry.pr-watch.{digest}"
plist_path = Path.home() / "Library" / "LaunchAgents" / f"{label}.plist"

plist = {
    "Label": label,
    "ProgramArguments": [
        str(bdc_root / "bin/bdc"),
        "watch-pr",
        "daemon",
        "--root",
        str(root),
        "--interval",
        str(interval),
        "--auto-remediate",
        "--dry-run",
    ],
    "RunAtLoad": True,
    "KeepAlive": False,
    "WorkingDirectory": str(root),
    "StandardOutPath": str(root / ".bdc" / "state" / "pr-watch" / "launchd.out.log"),
    "StandardErrorPath": str(root / ".bdc" / "state" / "pr-watch" / "launchd.err.log"),
}

if cmd == "install":
    if not apply:
        print(plistlib.dumps(plist, sort_keys=True).decode("utf-8"), end="")
        print(f"pr-watch-service: dry-run plist={plist_path}", file=sys.stderr)
        print("pr-watch-service: re-run with --apply --confirm-user to install", file=sys.stderr)
        sys.exit(0)
    if not confirm:
        print("pr-watch-service: install requires --apply --confirm-user", file=sys.stderr)
        sys.exit(2)
    plist_path.parent.mkdir(parents=True, exist_ok=True)
    root.joinpath(".bdc", "state", "pr-watch").mkdir(parents=True, exist_ok=True)
    plist_path.write_bytes(plistlib.dumps(plist, sort_keys=True))
    subprocess.run(["launchctl", "unload", str(plist_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    result = subprocess.run(["launchctl", "load", str(plist_path)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if result.returncode != 0:
        print(result.stderr.strip() or "launchctl load failed", file=sys.stderr)
        sys.exit(result.returncode)
    print(f"pr-watch-service: installed {plist_path}")
else:
    if not apply:
        print(f"pr-watch-service: dry-run remove plist={plist_path}")
        print("pr-watch-service: re-run with --apply --confirm-user to uninstall")
        sys.exit(0)
    if not confirm:
        print("pr-watch-service: uninstall requires --apply --confirm-user", file=sys.stderr)
        sys.exit(2)
    subprocess.run(["launchctl", "unload", str(plist_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if plist_path.exists():
        plist_path.unlink()
    print(f"pr-watch-service: uninstalled {plist_path}")
PY
    ;;
  *)
    usage >&2
    exit 3
    ;;
esac
