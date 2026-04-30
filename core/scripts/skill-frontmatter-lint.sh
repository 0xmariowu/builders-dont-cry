#!/usr/bin/env bash
# skill-frontmatter-lint.sh — lint Claude Code skill frontmatter against the local official-compatible standard.

set -u

SKILLS_DIR="${SKILLS_DIR:-${BDC_HOME:-$HOME/.bdc}/skills}"
REPO_ROOT="${REPO_ROOT:-$(git -C "${BDC_HOME:-$HOME/.bdc}" rev-parse --show-toplevel 2>/dev/null || printf '%s/.claude' "$HOME")}"

ALLOWED_FIELDS_RE='^(name|description|when_to_use|argument-hint|arguments|disable-model-invocation|user-invocable|allowed-tools|model|effort|context|agent|hooks|paths|shell):'

real_path() {
  python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"
}

is_owned_file() {
  local file_real repo_real
  file_real=$(real_path "$1")
  repo_real=$(real_path "$REPO_ROOT")
  case "$file_real" in
    "$repo_real"/*) return 0 ;;
    *) return 1 ;;
  esac
}

skill_file_for_arg() {
  local arg="$1"
  if [ -f "$arg" ]; then
    printf '%s\n' "$arg"
  elif [ -d "$arg" ] && [ -f "$arg/SKILL.md" ]; then
    printf '%s\n' "$arg/SKILL.md"
  elif [ -f "$SKILLS_DIR/$arg/SKILL.md" ]; then
    printf '%s\n' "$SKILLS_DIR/$arg/SKILL.md"
  else
    return 1
  fi
}

frontmatter() {
  local file="$1"
  awk '
    NR==1 && $0!="---" { exit 3 }
    NR==1 { next }
    /^---$/ { closed=1; exit 0 }
    { print }
    END { if (!closed) exit 4 }
  ' "$file"
}

field_value() {
  local key="$1"
  awk -v key="$key" '
    $0 ~ "^" key ":" {
      found=1
      sub("^" key ":[[:space:]]*", "")
      print
      next
    }
    found && $0 ~ /^[A-Za-z0-9_-]+:/ { exit }
    found && $0 ~ /^[[:space:]]+/ {
      gsub(/^[[:space:]]+/, "")
      print
      next
    }
  ' | sed -E 's/^[>|][[:space:]]*$//g' | tr '\n' ' ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//'
}

body_without_frontmatter() {
  local file="$1"
  awk '
    NR==1 && $0=="---" { in_fm=1; next }
    in_fm && /^---$/ { in_fm=0; body=1; next }
    body { print }
  ' "$file"
}

section_text() {
  local file="$1"
  local section="$2"
  body_without_frontmatter "$file" | awk -v wanted="## $section" '
    $0 == wanted { in_section=1; next }
    /^## / && in_section { exit }
    in_section { print }
  '
}

warn_body_anatomy() {
  local file="$1"
  local name="$2"
  local body common
  body=$(body_without_frontmatter "$file")

  if ! printf '%s\n' "$body" | grep -qE '^## (Verification|Done Definition)$'; then
    echo "[$name] WARN: body anatomy missing ## Verification or ## Done Definition"
  fi
  if ! printf '%s\n' "$body" | grep -qE '^## Red Flags$'; then
    echo "[$name] WARN: body anatomy missing ## Red Flags"
  fi
  if ! printf '%s\n' "$body" | grep -qE '^## Common Rationalizations$'; then
    echo "[$name] WARN: body anatomy missing ## Common Rationalizations"
  fi

  common=$(section_text "$file" "Common Rationalizations")
  if [ -n "$common" ] && ! printf '%s\n' "$common" | grep -qE '20[0-9]{2}-[0-9]{2}-[0-9]{2}|lessons\.md|BDC/|anti-pattern|incident|advisory|hypothesis'; then
    echo "[$name] WARN: Common Rationalizations has no incident/source citation; entries are advisory only"
  fi
}

lint_file() {
  local file="$1"
  local name="${2:-$(basename "$(dirname "$file")")}"
  local fail=0

  if [ ! -f "$file" ]; then
    echo "[$name] FAIL: SKILL.md missing ($file)"
    return 1
  fi

  local fm
  fm=$(frontmatter "$file")
  if [ $? -ne 0 ] || [ -z "$fm" ]; then
    echo "[$name] FAIL: missing frontmatter block"
    return 1
  fi

  local extra
  extra=$(printf '%s\n' "$fm" | grep -E '^[A-Za-z0-9_-]+:' | grep -Ev "$ALLOWED_FIELDS_RE" || true)
  if [ -n "$extra" ]; then
    echo "[$name] FAIL: unknown frontmatter field(s)"
    printf '%s\n' "$extra" | sed 's/^/       /'
    fail=1
  fi

  local fm_name
  fm_name=$(printf '%s\n' "$fm" | field_value name)
  if ! printf '%s' "$fm_name" | grep -Eq '^[a-z0-9-]+$'; then
    echo "[$name] FAIL: name must match [a-z0-9-]+ (got '$fm_name')"
    fail=1
  fi

  local desc
  desc=$(printf '%s\n' "$fm" | field_value description)
  if [ -z "$desc" ]; then
    echo "[$name] FAIL: description missing"
    fail=1
  else
    local len=${#desc}
    if [ "$len" -gt 1024 ]; then
      echo "[$name] FAIL: description length=$len, expected <=1024"
      fail=1
    fi
    if ! printf '%s' "$desc" | grep -Eqi '\bUse (only when|when|to|for|this when)\b'; then
      echo "[$name] FAIL: description should be trigger-only and start with/use a trigger phrase"
      fail=1
    fi
  fi

  local when_to_use
  when_to_use=$(printf '%s\n' "$fm" | field_value when_to_use)
  if [ -n "$when_to_use" ] && ! printf '%s' "$when_to_use" | grep -Eqi '\bUse (only when|when|to|for|this when)\b'; then
    echo "[$name] FAIL: when_to_use should use a trigger phrase"
    fail=1
  fi

  if [ "$fail" -eq 0 ]; then
    if is_owned_file "$file"; then
      echo "[$name] OK owned"
      warn_body_anatomy "$file" "$name"
    else
      echo "[$name] OK external"
    fi
  fi
  return "$fail"
}

lint_loop() {
  local mode="$1"
  local rc=0 d file name
  for d in "$SKILLS_DIR"/*; do
    [ -f "$d/SKILL.md" ] || continue
    file="$d/SKILL.md"
    name=$(basename "$d")
    if [ "$mode" = "owned-only" ] && ! is_owned_file "$file"; then
      echo "[$name] SKIP external symlink"
      continue
    fi
    if [ "$mode" = "report-all" ]; then
      lint_file "$file" "$name" || true
    else
      lint_file "$file" "$name" || rc=1
    fi
  done
  return "$rc"
}

self_test() {
  local tmp rc=0
  tmp=$(mktemp -d)
  trap "rm -rf '$tmp'" EXIT

  mkdir -p "$tmp/good" "$tmp/extra" "$tmp/bad-name" "$tmp/no-trigger" "$tmp/no-close"

  cat > "$tmp/good/SKILL.md" <<'EOF'
---
name: good-skill
description: Use when the user asks for a well-scoped workflow that should be routed into this test skill.
when_to_use: Use when a test needs an additional official field.
allowed-tools:
  - Bash
---
# Good
EOF

  cat > "$tmp/extra/SKILL.md" <<'EOF'
---
name: extra-skill
description: Use when the user asks for this test skill.
status: active
---
# Extra
EOF

  cat > "$tmp/bad-name/SKILL.md" <<'EOF'
---
name: Bad_Name
description: Use when the user asks for this test skill.
---
# Bad
EOF

  cat > "$tmp/no-trigger/SKILL.md" <<'EOF'
---
name: no-trigger
description: A workflow implementation manual without a trigger phrase.
---
# No Trigger
EOF

  cat > "$tmp/no-close/SKILL.md" <<'EOF'
---
name: no-close
description: Use when the user asks for malformed frontmatter coverage.
# Missing closing marker
EOF

  if lint_file "$tmp/good/SKILL.md" good >/dev/null; then
    echo "[self-test] OK: good fixture passed"
  else
    echo "[self-test] FAIL: good fixture rejected"; rc=1
  fi

  if lint_file "$tmp/extra/SKILL.md" extra >/dev/null 2>&1; then
    echo "[self-test] FAIL: extra field accepted"; rc=1
  else
    echo "[self-test] OK: extra field rejected"
  fi

  if lint_file "$tmp/bad-name/SKILL.md" bad-name >/dev/null 2>&1; then
    echo "[self-test] FAIL: bad name accepted"; rc=1
  else
    echo "[self-test] OK: bad name rejected"
  fi

  if lint_file "$tmp/no-trigger/SKILL.md" no-trigger >/dev/null 2>&1; then
    echo "[self-test] FAIL: missing trigger accepted"; rc=1
  else
    echo "[self-test] OK: missing trigger rejected"
  fi

  if lint_file "$tmp/no-close/SKILL.md" no-close >/dev/null 2>&1; then
    echo "[self-test] FAIL: missing closing marker accepted"; rc=1
  else
    echo "[self-test] OK: missing closing marker rejected"
  fi

  return "$rc"
}

main() {
  if [ $# -eq 0 ]; then
    echo "usage: $0 --self-test | --owned-only | --report-all | <SKILL.md|skill-dir|skill-name>" >&2
    return 2
  fi

  case "$1" in
    --self-test) self_test ;;
    --owned-only) lint_loop owned-only ;;
    --report-all) lint_loop report-all ;;
    *)
      local file
      file=$(skill_file_for_arg "$1") || { echo "FAIL: cannot locate skill '$1'" >&2; return 2; }
      lint_file "$file"
      ;;
  esac
}

main "$@"
