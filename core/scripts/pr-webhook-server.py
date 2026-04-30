#!/usr/bin/env python3
import argparse
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description="Record PR webhook dirty markers for PR watch.")
    parser.add_argument("--root", default=".")
    parser.add_argument("--repo", required=True)
    parser.add_argument("--pr", required=True)
    parser.add_argument("--event", default="webhook")
    args = parser.parse_args()

    root = Path(args.root).resolve()
    dirty_dir = root / ".bdc" / "state" / "pr-watch" / "webhooks"
    dirty_dir.mkdir(parents=True, exist_ok=True)
    record = {
        "schema_version": 1,
        "repo": args.repo,
        "pr": int(args.pr),
        "event": args.event,
        "received_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
    }
    dirty_file = dirty_dir / "dirty.jsonl"
    with dirty_file.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, sort_keys=True) + "\n")

    subprocess.run(
        [
            str(Path(__file__).resolve().parents[2] / "core/scripts/watch-pr.sh"),
            "event",
            args.repo,
            args.pr,
            "--type",
            "webhook_dirty",
            "--payload",
            args.event,
            "--root",
            str(root),
        ],
        check=True,
    )
    print(f"pr-webhook-server: dirty {args.repo}#{args.pr}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
