#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TARGET_ROOT="${TARGET_ROOT:-$(cd "${SCRIPT_DIR}/.." && pwd -P)}"

all_files=0
dirs=()

while (($# > 0)); do
  case "$1" in
    --all)
      all_files=1
      ;;
    --help|-h)
      echo "usage: artifact-frontmatter-check.sh [--all] <dir> [dir ...]"
      exit 0
      ;;
    --*)
      echo "[artifact-frontmatter-check] FAIL: unknown option: $1"
      exit 1
      ;;
    *)
      dirs+=("$1")
      ;;
  esac
  shift
done

if (( ${#dirs[@]} == 0 )); then
  echo "usage: artifact-frontmatter-check.sh [--all] <dir> [dir ...]" >&2
  exit 2
fi

python3 - "$TARGET_ROOT" "$all_files" "${dirs[@]}" <<'PY'
from __future__ import annotations

import os
import sys
import time
from pathlib import Path
from typing import Any, Optional

try:
    import yaml  # type: ignore
except Exception:  # pragma: no cover - depends on local environment
    yaml = None

target_root = Path(sys.argv[1]).resolve()
check_all = sys.argv[2] == "1"
roots = [Path(arg).expanduser() for arg in sys.argv[3:]]
window_days = 14
window_seconds = window_days * 24 * 60 * 60
now = time.time()
failures: list[tuple[Path, str]] = []
validated = 0
matched_markdown = 0


def manual_frontmatter(raw: str) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for line in raw.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or ":" not in stripped:
            continue
        key, value = stripped.split(":", 1)
        key = key.strip()
        if not key:
            continue
        result[key] = value.strip().strip("\"'")
    return result


def parse_frontmatter(path: Path) -> dict[str, Any]:
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError as exc:
        raise UnicodeDecodeError(
            exc.encoding,
            exc.object,
            exc.start,
            exc.end,
            f"{exc.reason} while reading {path}",
        ) from exc
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return {}
    end_index = None
    for index, line in enumerate(lines[1:], 1):
        if line.strip() == "---":
            end_index = index
            break
    if end_index is None:
        return {}

    raw = "\n".join(lines[1:end_index])
    if yaml is not None:
        try:
            parsed = yaml.safe_load(raw)
            if isinstance(parsed, dict):
                return {str(key): value for key, value in parsed.items()}
        except Exception:
            pass
    return manual_frontmatter(raw)


def present(frontmatter: dict[str, Any], key: str) -> bool:
    value = frontmatter.get(key)
    if value is None:
        return False
    if isinstance(value, str) and value.strip() == "":
        return False
    return True


def path_has_segment(path: Path, segment: str) -> bool:
    return segment in path.parts


def under_archive(path: Path) -> bool:
    return "_archive" in path.parts


def artifact_type(path: Path, frontmatter: dict[str, Any]) -> Optional[str]:
    kind = str(frontmatter.get("kind", "")).strip().lower()
    type_field = str(frontmatter.get("type", "")).strip().lower()

    if kind == "handoff" or type_field == "handoff" or path_has_segment(path, "handoff"):
        return "HANDOFF"
    if (path_has_segment(path, "plans") and not under_archive(path)) or kind == "plan":
        return "PLAN"
    if path_has_segment(path, "experience") or type_field == "experience":
        return "EXPERIENCE"
    return None


def missing_reason(kind: str, frontmatter: dict[str, Any]) -> Optional[str]:
    if kind == "HANDOFF":
        for field in ("kind", "status"):
            if not present(frontmatter, field):
                return field
        if not any(present(frontmatter, field) for field in ("last_session", "date", "timestamp")):
            return "one of {last_session,date,timestamp}"
    elif kind == "PLAN":
        if not present(frontmatter, "status"):
            return "status"
        if not any(present(frontmatter, field) for field in ("date", "timestamp")):
            return "one of {date,timestamp}"
    elif kind == "EXPERIENCE":
        if not present(frontmatter, "date"):
            return "date"
        if not any(present(frontmatter, field) for field in ("project", "type")):
            return "one of {project,type}"
    return None


def display_path(path: Path) -> str:
    try:
        return str(path.resolve().relative_to(target_root))
    except ValueError:
        return str(path)


for root in roots:
    if not root.exists():
        continue
    for dirpath, _, filenames in os.walk(root):
        for filename in filenames:
            if not filename.endswith(".md"):
                continue
            if filename.startswith("._"):
                continue
            path = Path(dirpath) / filename
            matched_markdown += 1
            if not check_all and now - path.stat().st_mtime > window_seconds:
                continue

            frontmatter = parse_frontmatter(path)
            kind = artifact_type(path, frontmatter)
            if kind is None:
                continue

            reason = missing_reason(kind, frontmatter)
            if reason is not None:
                failures.append((path, reason))
            validated += 1

if failures:
    for path, reason in failures:
        print(f"FAIL {display_path(path)}: missing field {reason}")
    print(f"[artifact-frontmatter-check] FAIL: {len(failures)} file(s) violating")
    raise SystemExit(1)

window = "all files" if check_all else f"last {window_days} days"
if validated == 0:
    dirs = " ".join(str(root) for root in roots)
    print(f"[artifact-frontmatter-check] WARN: no artifact files matched in {dirs}")
    raise SystemExit(0)

print(f"[artifact-frontmatter-check] OK: {validated} files validated ({window})")
PY
