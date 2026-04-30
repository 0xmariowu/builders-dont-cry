#!/usr/bin/env bash
# skill-zero-delete-check.sh — verify a skill rewrite preserved all original content.
#
# Prerequisite: run `skill-backup-all.sh` BEFORE rewriting the skill, so a
# `SKILL.md.bak` snapshot exists alongside the current `SKILL.md`. This script
# compares the .bak against the current state; without a .bak it cannot run
# and exits with a path-construction error on the missing file.
# Workflow: skill-backup-all.sh → rewrite skill → skill-zero-delete-check.sh.
#
# Compares a snapshot SKILL.md.bak against the current skill (SKILL.md + references/*.md).
# Extracts characteristic phrases from the .bak (H2/H3 headings + ## emphasized lines)
# and greps for each in the new structure. Any phrase missing → FAIL.
#
# Usage:
#   skill-zero-delete-check.sh <skill-name>     check one skill (resolves symlink)
#   skill-zero-delete-check.sh --self-test      run internal fixture test

set -u

SKILLS_DIR="${SKILLS_DIR:-${BDC_HOME:-$HOME/.bdc}/skills}"

# resolve_skill_dir <name> -> echoes the real directory path
resolve_skill_dir() {
  local name="$1"
  local link="$SKILLS_DIR/$name"
  if [ -L "$link" ]; then
    readlink "$link"
  else
    echo "$link"
  fi
}

# extract_phrases <bak-path> -> prints one phrase per line
# Heuristics: strip leading '#' from H2/H3 lines, take first 60 chars; emit
# - H2 / H3 / H4 headings (## / ### / ####)
# - lines starting with **bold** patterns
extract_phrases() {
  local bak="$1"
  awk '
    /^#{2,4}[[:space:]]/ {
      # heading: drop leading hashes + space, normalize whitespace
      sub(/^#+[[:space:]]+/, "")
      gsub(/[[:space:]]+/, " ")
      if (length($0) >= 4) print
      next
    }
    /^[*]{2}[^*]+[*]{2}/ {
      # bold-led line: extract first **...** content
      match($0, /[*]{2}[^*]+[*]{2}/)
      if (RSTART) {
        s = substr($0, RSTART+2, RLENGTH-4)
        gsub(/[[:space:]]+/, " ", s)
        if (length(s) >= 4) print s
      }
      next
    }
  ' "$bak" | awk '!seen[$0]++'  # dedupe
}

# check_one <skill-name>
check_one() {
  local name="$1"
  local dir; dir=$(resolve_skill_dir "$name")
  local bak="$dir/SKILL.md.bak"
  if ! [ -f "$bak" ]; then echo "[$name] FAIL: missing $bak"; return 1; fi

  local current="$dir/SKILL.md"
  local refs_glob="$dir/references"
  if ! [ -f "$current" ]; then echo "[$name] FAIL: missing $current"; return 1; fi

  # collect search corpus = SKILL.md + references/*.md (if exists)
  local corpus
  corpus=$(mktemp)
  trap "rm -f $corpus" RETURN
  cat "$current" > "$corpus"
  if [ -d "$refs_glob" ]; then
    cat "$refs_glob"/*.md >> "$corpus" 2>/dev/null || true
  fi

  local missing=0 total=0
  while IFS= read -r phrase; do
    [ -z "$phrase" ] && continue
    total=$((total + 1))
    # use fixed-string grep to avoid regex issues; case-insensitive
    if ! grep -qiF -- "$phrase" "$corpus"; then
      echo "[$name] MISSING: $phrase"
      missing=$((missing + 1))
    fi
  done < <(extract_phrases "$bak")

  echo "[$name] checked=$total missing=$missing"
  [ "$missing" -eq 0 ]
}

run_self_test() {
  local tmp; tmp=$(mktemp -d)
  trap "rm -rf $tmp" EXIT

  # build a fake skill directory layout
  mkdir -p "$tmp/skills/foo/references"
  cat > "$tmp/skills/foo/SKILL.md.bak" <<'EOF'
# Original

## Trigger
some words.

## Decision Tree
**Important point**: do this.

### Edge cases
- handle X
EOF

  # case A: identical content -> PASS
  cp "$tmp/skills/foo/SKILL.md.bak" "$tmp/skills/foo/SKILL.md"
  SKILLS_DIR="$tmp/skills" bash "$0" foo > "$tmp/A.log" 2>&1
  rcA=$?

  # case B: split across SKILL + references -> PASS
  cat > "$tmp/skills/foo/SKILL.md" <<'EOF'
# Slimmed

## Trigger
moved here.

See references/details.md.
EOF
  cat > "$tmp/skills/foo/references/details.md" <<'EOF'
## Decision Tree
**Important point**: do this.

### Edge cases
- handle X
EOF
  SKILLS_DIR="$tmp/skills" bash "$0" foo > "$tmp/B.log" 2>&1
  rcB=$?

  # case C: phrase actually deleted -> FAIL
  rm "$tmp/skills/foo/references/details.md"
  cat > "$tmp/skills/foo/SKILL.md" <<'EOF'
# Slimmed

## Trigger
only this remains.
EOF
  SKILLS_DIR="$tmp/skills" bash "$0" foo > "$tmp/C.log" 2>&1
  rcC=$?

  local rc=0
  [ $rcA -eq 0 ] && echo "[self-test] OK: identical content passes" || { echo "[self-test] FAIL A (rc=$rcA)"; cat "$tmp/A.log"; rc=1; }
  [ $rcB -eq 0 ] && echo "[self-test] OK: split into references passes" || { echo "[self-test] FAIL B (rc=$rcB)"; cat "$tmp/B.log"; rc=1; }
  [ $rcC -ne 0 ] && echo "[self-test] OK: deletion detected" || { echo "[self-test] FAIL C: deletion not detected"; cat "$tmp/C.log"; rc=1; }
  return $rc
}

main() {
  if [ $# -eq 0 ]; then echo "usage: $0 <skill-name> | --self-test" >&2; exit 2; fi
  if [ "$1" = "--self-test" ]; then run_self_test; exit $?; fi
  check_one "$1"
}

main "$@"
