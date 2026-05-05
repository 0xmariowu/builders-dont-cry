#!/usr/bin/env python3
import io
import os
import sys
import tarfile
from pathlib import Path

from e2b import Sandbox


ROOT = Path(__file__).resolve().parents[2]


def make_archive() -> bytes:
    buffer = io.BytesIO()
    skip = {".git", ".bdc", "dist", "__pycache__"}
    with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
        for path in sorted(ROOT.rglob("*")):
            rel = path.relative_to(ROOT)
            if any(part in skip for part in rel.parts):
                continue
            if path.name == ".DS_Store":
                continue
            archive.add(path, arcname=rel)
    return buffer.getvalue()


def run_or_fail(sandbox, command: str, timeout: int = 600) -> None:
    result = sandbox.commands.run(command, cwd="/tmp/bdc", timeout=timeout)
    if getattr(result, "stdout", ""):
        print(result.stdout, end="" if result.stdout.endswith("\n") else "\n")
    if getattr(result, "stderr", ""):
        print(result.stderr, end="" if result.stderr.endswith("\n") else "\n", file=sys.stderr)
    if result.exit_code != 0:
        raise SystemExit(result.exit_code)


def ensure_remote_deps(sandbox) -> None:
    install = """
set -e
if command -v jq >/dev/null 2>&1; then
  exit 0
fi
if command -v apt-get >/dev/null 2>&1; then
  if [ "$(id -u)" = "0" ]; then
    apt-get update >/dev/null && apt-get install -y jq >/dev/null
  elif command -v sudo >/dev/null 2>&1; then
    sudo apt-get update >/dev/null && sudo apt-get install -y jq >/dev/null
  else
    echo "jq missing and sudo unavailable" >&2
    exit 1
  fi
else
  echo "jq missing and apt-get unavailable" >&2
  exit 1
fi
"""
    run_or_fail(sandbox, install, timeout=300)


def main() -> int:
    if not os.environ.get("E2B_API_KEY"):
        print("e2b-remote: E2B_API_KEY is required", file=sys.stderr)
        return 3

    template = os.environ.get("BDC_E2B_TEMPLATE", "base")
    archive = make_archive()
    sandbox = Sandbox.create(template=template, timeout=1800, metadata={"project": "builders-dont-cry"})
    print(f"e2b-remote: sandbox={sandbox.sandbox_id} template={template}")
    try:
        sandbox.files.write("/tmp/bdc.tar.gz", archive)
        sandbox.commands.run("rm -rf /tmp/bdc && mkdir -p /tmp/bdc", timeout=60)
        run_or_fail(sandbox, "tar -xzf /tmp/bdc.tar.gz -C /tmp/bdc", timeout=120)
        ensure_remote_deps(sandbox)
        run_or_fail(sandbox, "git config --global user.email bdc@example.com && git config --global user.name 'BDC E2B'", timeout=60)
        run_or_fail(sandbox, "git init && git add . && git commit -m 'E2B release fixture'", timeout=180)
        run_or_fail(sandbox, "bash tests/local-matrix.sh", timeout=300)
        run_or_fail(sandbox, "bash tests/harness-deterministic.sh", timeout=300)
        run_or_fail(sandbox, "bash tests/release-artifact-scan.sh", timeout=300)
        run_or_fail(sandbox, "bash tests/smoke.sh", timeout=900)
    finally:
        sandbox.kill()
    print("e2b-remote: ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
