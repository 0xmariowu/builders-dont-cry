#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
out="$ROOT/dist"

usage() {
  cat <<'USAGE'
build-dist.sh [--out <dir>]
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --out) out="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'build-dist: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

out="$(mkdir -p "$(dirname "$out")" && cd "$(dirname "$out")" && pwd)/$(basename "$out")"
out_base="$(basename "$out")"
case "$out" in
  "$ROOT"/dist|"$ROOT"/dist/*|/tmp/*) ;;
  *)
    if [ "$out_base" = "dist" ]; then
      :
    else
    printf 'build-dist: refusing to replace non-dist output outside repo or /tmp: %s\n' "$out" >&2
    exit 2
    fi
    ;;
esac

rm -rf "$out"
mkdir -p \
  "$out/claude-code/.claude-plugin" \
  "$out/claude-code/.claude/commands" \
  "$out/claude-code/skills" \
  "$out/codex/.codex-plugin" \
  "$out/codex/skills" \
  "$out/cursor/.cursor/rules" \
  "$out/project"

copy_skills() {
  local dest="$1"
  cp -R "$ROOT/core/skills/." "$dest/"
}

copy_skills "$out/claude-code/skills"
copy_skills "$out/codex/skills"

cp "$ROOT/adapters/claude-code/CLAUDE.md" "$out/claude-code/CLAUDE.md"
cp "$ROOT/adapters/codex/AGENTS.md" "$out/codex/AGENTS.md"
cp "$ROOT/adapters/cursor/bdc.mdc" "$out/cursor/.cursor/rules/bdc.mdc"

for command in idea plan execute autoloop verify ship handoff pickup watch-pr health; do
  cat > "$out/claude-code/.claude/commands/${command}.md" <<EOF
# /${command}

Use Builders Don't Cry for the ${command} stage.

Prefer the matching BDC skill and runtime gate. Run \`bdc doctor\` first when the project state is unclear.
EOF
done

cat > "$out/claude-code/.claude-plugin/plugin.json" <<'JSON'
{
  "name": "builders-dont-cry",
  "version": "0.1.0",
  "description": "Proof-driven agent harness for indie AI builders.",
  "author": {
    "name": "Builders Don't Cry"
  },
  "license": "MIT",
  "skills": "./skills",
  "commands": "./.claude/commands",
  "interface": {
    "displayName": "Builders Don't Cry",
    "shortDescription": "Turn AI-written code into shippable products.",
    "category": "Productivity"
  }
}
JSON

cat > "$out/codex/.codex-plugin/plugin.json" <<'JSON'
{
  "name": "builders-dont-cry",
  "version": "0.1.0",
  "description": "Proof-driven agent harness for indie AI builders.",
  "author": {
    "name": "Builders Don't Cry",
    "url": "https://github.com/builders-dont-cry/builders-dont-cry"
  },
  "homepage": "https://github.com/builders-dont-cry/builders-dont-cry",
  "repository": "https://github.com/builders-dont-cry/builders-dont-cry",
  "license": "MIT",
  "keywords": ["ai-builder", "agent", "harness", "verification"],
  "skills": "./skills/",
  "interface": {
    "displayName": "Builders Don't Cry",
    "shortDescription": "Turn AI-written code into shippable products.",
    "longDescription": "BDC adds atomic plans, evidence gates, handoff/pickup, PR watch, and ship checks to agentic product work.",
    "developerName": "Builders Don't Cry",
    "category": "Productivity",
    "capabilities": ["Interactive", "Write"],
    "defaultPrompt": [
      "Turn this idea into an atomic BDC plan.",
      "Execute this BDC plan with evidence.",
      "Verify this work before shipping."
    ],
    "brandColor": "#111827"
  }
}
JSON

cat > "$out/claude-code/README.md" <<'MD'
# Builders Don't Cry for Claude Code

Copy this directory into a Claude Code plugin location, or use the project installer from the repository root.

Run:

```bash
bdc doctor
```
MD

cat > "$out/codex/README.md" <<'MD'
# Builders Don't Cry for Codex

This package contains a Codex plugin manifest, BDC skills, and the AGENTS.md projection.

Run:

```bash
bdc doctor
```
MD

cat > "$out/cursor/README.md" <<'MD'
# Builders Don't Cry for Cursor

Cursor uses the rules projection and the shared BDC CLI runtime.

Run:

```bash
bdc doctor
```
MD

cp -R "$ROOT/bin" "$out/project/bin"
cp -R "$ROOT/core" "$out/project/core"
cp -R "$ROOT/runtime" "$out/project/runtime"
cp "$ROOT/install.sh" "$out/project/install.sh"
cp "$ROOT/README.md" "$out/project/README.md"
cp "$ROOT/LICENSE" "$out/project/LICENSE"

printf 'build-dist: wrote %s\n' "$out"
