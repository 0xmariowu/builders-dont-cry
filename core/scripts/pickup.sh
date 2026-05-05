#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
pickup.sh --list --human [--root <path>] [--filter <text>]
pickup.sh --hint --ai [--root <path>]
pickup.sh --mapping [--root <path>]
pickup.sh --load <id> [--root <path>]
USAGE
}

mode=""
load_id=""
root="."
filter=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --list) mode="list"; shift ;;
    --human) shift ;;
    --hint) mode="hint"; shift ;;
    --ai) shift ;;
    --mapping) mode="mapping"; shift ;;
    --load) mode="load"; load_id="$2"; shift 2 ;;
    --root) root="$2"; shift 2 ;;
    --filter) filter="$2"; shift 2 ;;
    *) printf 'pickup: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$mode" ]; then
  usage >&2
  exit 3
fi

python3 - "$mode" "$load_id" "$root" "$filter" <<'PY'
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

mode, load_id, root_arg, filter_text = sys.argv[1:5]
root = Path(root_arg).resolve()
handoff_dir = Path(os.environ.get("BDC_HOME", str(Path.home() / ".bdc"))).expanduser() / "handoff"

def parse_frontmatter(path: Path):
    text = path.read_text(encoding="utf-8")
    if not text.startswith("---\n"):
        return {}, text
    end = text.find("\n---\n", 4)
    if end == -1:
        return {}, text
    raw = text[4:end]
    meta = {}
    for line in raw.splitlines():
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        meta[key.strip()] = value.strip().strip('"')
    return meta, text

items = []
if handoff_dir.exists():
    for path in sorted(handoff_dir.glob("*.md"), key=lambda p: p.stat().st_mtime, reverse=True):
        meta, text = parse_frontmatter(path)
        if meta.get("kind") != "handoff":
            continue
        title = meta.get("title") or path.stem
        project = meta.get("project") or root.name
        if filter_text and filter_text.lower() not in f"{title} {project} {path.name}".lower():
            continue
        age_seconds = max(0, int(datetime.now(timezone.utc).timestamp() - path.stat().st_mtime))
        if age_seconds < 60:
            age = f"{age_seconds}s ago"
        elif age_seconds < 3600:
            age = f"{age_seconds // 60}m ago"
        elif age_seconds < 86400:
            age = f"{age_seconds // 3600}h ago"
        else:
            age = f"{age_seconds // 86400}d ago"
        badges = []
        if project == root.name:
            badges.append("cwd")
        if "Related PRs" in text or "prs:" in text:
            badges.append("pr")
        items.append({
            "id": str(len(items) + 1),
            "title": title,
            "project": project,
            "age": age,
            "path": str(path),
            "badges": badges,
        })

if mode == "hint":
    if not items:
        print("BDC pickup: no handoffs found")
    else:
        latest = items[0]
        print(f"BDC pickup: {len(items)} handoff(s), latest #{latest['id']} {latest['title']} ({latest['age']})")
elif mode == "mapping":
    print(json.dumps(items, indent=2, sort_keys=True))
elif mode == "list":
    if not items:
        print("BDC pickup: no handoffs found")
    else:
        print("BDC pickup candidates")
        print("#  topic                              project              last       badges")
        print("-- ---------------------------------- -------------------- ---------- ----------")
        for item in items[:8]:
            badges = ",".join(item["badges"]) if item["badges"] else "-"
            print(f"{item['id']:>2} {item['title'][:34]:<34} {item['project'][:20]:<20} {item['age']:<10} {badges}")
        print("\nType `bdc pickup --load <id>` to load one. Anything else means clean session.")
elif mode == "load":
    if not re.match(r"^[0-9]+$", load_id or ""):
        print("pickup: --load requires a numeric id", file=sys.stderr)
        sys.exit(3)
    match = next((item for item in items if item["id"] == load_id), None)
    if not match:
        print(f"pickup: no handoff candidate #{load_id}", file=sys.stderr)
        sys.exit(1)
    print(Path(match["path"]).read_text(encoding="utf-8"))
PY
