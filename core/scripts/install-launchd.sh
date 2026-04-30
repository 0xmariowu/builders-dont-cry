#!/usr/bin/env bash
# install-launchd.sh — install the watch-pr-daemon launchd agent.
#
# DEFAULT: --dry-run (prints what it would do, does not write or load)
# Use --apply to actually copy the plist and `launchctl load` it.
#
# Why dry-run by default: launchd KeepAlive=true means the daemon will
# auto-respawn whenever the user logs in / wakes from sleep — that is a
# side effect you should consciously approve, not stumble into.

set -euo pipefail

PLIST_SRC="$(cd "$(dirname "$0")/.." && pwd)/launchd/com.builder.watch-pr-daemon.plist"
PLIST_DST="$HOME/Library/LaunchAgents/com.builder.watch-pr-daemon.plist"
LABEL="com.builder.watch-pr-daemon"

MODE="${1:---dry-run}"

if [ "$MODE" != "--apply" ] && [ "$MODE" != "--dry-run" ] && [ "$MODE" != "--unload" ]; then
  echo "Usage: $0 [--dry-run | --apply | --unload]"
  exit 1
fi

case "$MODE" in
  --dry-run)
    echo "DRY-RUN — no changes will be made"
    echo "  source plist:  $PLIST_SRC"
    echo "  dest plist:    $PLIST_DST"
    echo "  label:         $LABEL"
    echo
    echo "Would run:"
    echo "  cp '$PLIST_SRC' '$PLIST_DST'"
    echo "  launchctl unload '$PLIST_DST' 2>/dev/null || true"
    echo "  launchctl load '$PLIST_DST'"
    echo "  launchctl list | grep $LABEL"
    echo
    echo "Re-run with --apply to actually install."
    ;;
  --apply)
    [ -f "$PLIST_SRC" ] || { echo "source plist missing: $PLIST_SRC" >&2; exit 1; }
    mkdir -p "$(dirname "$PLIST_DST")"
    cp "$PLIST_SRC" "$PLIST_DST"
    launchctl unload "$PLIST_DST" 2>/dev/null || true
    launchctl load "$PLIST_DST"
    echo "Installed. launchctl list:"
    launchctl list | grep "$LABEL" || echo "(not yet showing — give it a moment)"
    ;;
  --unload)
    if [ -f "$PLIST_DST" ]; then
      launchctl unload "$PLIST_DST" 2>/dev/null || true
      rm -f "$PLIST_DST"
      echo "Unloaded and removed: $PLIST_DST"
    else
      echo "Nothing to unload at $PLIST_DST"
    fi
    ;;
esac
