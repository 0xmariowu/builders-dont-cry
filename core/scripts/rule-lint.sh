#!/usr/bin/env bash
# rule-lint.sh — advisory lint for generated MD behavior rules.
#
# Scope:
#   - CLAUDE.md
#   - standards/*.md
#   - skills/*/SKILL.md
#   - skills/*/references/*.md
#
# This is advisory only. It reports rule-writing smells from
# standards/rule-writing.md and exits 0 in normal advisory mode.

set -uo pipefail

ROOT="${RULE_LINT_ROOT:-${BDC_HOME:-$HOME/.bdc}}"
MAX_WARN="${RULE_LINT_MAX_WARN:-40}"
WARN_COUNT=0
PRINTED_LIMIT=0
RESPECT_ALLOWLIST=0
STRICT_KERNEL=0

usage() {
  cat >&2 <<'USAGE'
usage: rule-lint.sh --advisory [--respect-allowlist]
       rule-lint.sh --strict-kernel
       rule-lint.sh --self-test
       rule-lint.sh --strict-kernel --self-test-kernel
USAGE
}

strip_quotes() {
  local value="$1"
  value="${value#\"}"
  value="${value%\"}"
  value="${value#\`}"
  value="${value%\`}"
  printf '%s' "$value"
}

is_allowlisted() {
  local file="$1" line="$2" code="$3"
  local allowlist="$ROOT/standards/rule-lint-allowlist.md"
  local abs_file="$ROOT/$file"
  local source_line

  [ "$RESPECT_ALLOWLIST" -eq 1 ] || return 1
  [ -f "$allowlist" ] || return 1
  [ -f "$abs_file" ] || return 1

  source_line=$(sed -n "${line}p" "$abs_file")

  awk -v want_file="$file" -v want_code="$code" -v source_line="$source_line" '
    function trim(v) { gsub(/^[ \t]+|[ \t]+$/, "", v); return v }
    function clean(v) {
      v=trim(v)
      gsub(/^["`]|["`]$/, "", v)
      return v
    }
    function matched() {
      return f == want_file && c == want_code && r != "" && a != "" && index(source_line, a) > 0
    }
    /^file:[ \t]*/ {
      if (matched()) {
        found=1
      }
      f=clean(substr($0, index($0, ":") + 1))
      c=""
      a=""
      r=""
      next
    }
    /^code:[ \t]*/ { c=clean(substr($0, index($0, ":") + 1)); next }
    /^anchor:[ \t]*/ { a=clean(substr($0, index($0, ":") + 1)); next }
    /^reason:[ \t]*/ { r=clean(substr($0, index($0, ":") + 1)); next }
    END {
      if (matched()) {
        found=1
      }
      exit found ? 0 : 1
    }
  ' "$allowlist"
}

emit_warning() {
  local file="$1" line="$2" code="$3" text="$4"
  if is_allowlisted "$file" "$line" "$code"; then
    return 0
  fi
  WARN_COUNT=$((WARN_COUNT+1))
  if [ "$WARN_COUNT" -le "$MAX_WARN" ]; then
    printf 'WARN %s:%s [%s] %s\n' "$file" "$line" "$code" "$text"
  elif [ "$PRINTED_LIMIT" -eq 0 ]; then
    printf 'WARN limit reached (%s); suppressing remaining warnings\n' "$MAX_WARN"
    PRINTED_LIMIT=1
  fi
}

owned_md_files() {
  local root="$1"

  [ -f "$root/CLAUDE.md" ] && printf '%s\n' "$root/CLAUDE.md"
  [ -d "$root/standards" ] && find "$root/standards" -maxdepth 1 -type f -name '*.md' -print
  [ -d "$root/skills" ] && find "$root/skills" \
    \( -path '*/.git/*' -o -path '*/node_modules/*' -o -path '*/venv/*' -o -path '*/.venv/*' -o -path '*/merged-skills/*' -o -path '*/handoff-workspace/snapshot/*' \) -prune -o \
    \( -path '*/SKILL.md' -o -path '*/references/*.md' \) -type f -print
}

kernel_md_files() {
  local root="$1"
  local path

  for path in \
    CLAUDE.md \
    standards/rule-system-map.md \
    standards/rule-lint-allowlist.md \
    standards/rule-writing.md \
    standards/plan-management.md \
    standards/model-router.md \
    standards/dispatch.md \
    standards/skill-frontmatter.md \
    standards/source-driven-development.md \
    standards/session-protocol.md
  do
    [ -f "$root/$path" ] && printf '%s\n' "$root/$path"
  done
}

lint_file() {
  local file="$1"
  local rel="${file#$ROOT/}"
  local lineno code message

  while IFS=$'\t' read -r lineno code message; do
    [ -n "$lineno" ] || continue
    emit_warning "$rel" "$lineno" "$code" "$message"
  done < <(awk '
    {
      lower=tolower($0)
      if ($0 ~ /^```/) {
        skip[NR]=1
        in_fence = !in_fence
        next
      }
      if (lower ~ /rule-lint:[[:space:]]*(example|anti-example)-start/) {
        skip[NR]=1
        in_example=1
        next
      }
      if (lower ~ /rule-lint:[[:space:]]*(example|anti-example)-end/) {
        skip[NR]=1
        in_example=0
        next
      }
      if (in_fence || in_example) {
        skip[NR]=1
        next
      }
      lines[NR]=$0
      if (lower ~ /(^|[^a-z])(be careful|use caution)([^a-z]|$)/) {
        print NR "\t" "vague-caution" "\t" "Name the blocked action or decision point instead of vague caution."
      }
      if (lower ~ /you are a (careful|security-conscious|senior|pragmatic|excellent)/) {
        print NR "\t" "identity-rule" "\t" "Replace identity text with an observable action."
      }
      if ($0 ~ /(^|[^A-Za-z-])(ALWAYS|Always|NEVER|Never)([^A-Za-z-]|$)/ &&
          lower !~ /(^|[^a-z])(exception|unless|except|when|if)([^a-z]|$)/ &&
          lower !~ /only (when|if)/) {
        print NR "\t" "absolute-without-boundary" "\t" "Add Exception/Unless or a scoped trigger to absolute rules."
      }
    }
    END {
      for (i=1; i<=NR; i++) {
        if (skip[i]) {
          continue
        }
        if (lines[i] ~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/) {
          has_because = (lines[i] ~ /Because:/)
          if (lines[i] !~ /Instead/ && !skip[i+1] && lines[i+1] !~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/) {
            has_because = has_because || (lines[i+1] ~ /Because:/)
          }
          if (lines[i] !~ /Instead/ &&
              !skip[i+1] &&
              !skip[i+2] &&
              lines[i+1] !~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/ &&
              lines[i+2] !~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/) {
            has_because = has_because || (lines[i+2] ~ /Because:/)
          }
          if (!has_because) {
            print i "\t" "missing-because" "\t" "Add a short Because: clause to action-shaped rules."
          }
        }
      }
    }
  ' "$file")
}

lint_line_patterns() {
  local file="$1"
  local rel="${file#$ROOT/}"
  local lineno=0 line

  while IFS= read -r line || [ -n "$line" ]; do
    lineno=$((lineno+1))

    if printf '%s' "$line" | grep -qiE '\b(be careful|use caution)\b'; then
      emit_warning "$rel" "$lineno" "vague-caution" "Name the blocked action or decision point instead of vague caution."
    fi

    if printf '%s' "$line" | grep -qiE '\byou are a (careful|security-conscious|senior|pragmatic|excellent)'; then
      emit_warning "$rel" "$lineno" "identity-rule" "Replace identity text with an observable action."
    fi

    if printf '%s' "$line" | grep -qE '\b(ALWAYS|Always|NEVER|Never)\b'; then
      if ! printf '%s' "$line" | grep -qiE '\b(Exception|Unless|except|only when|only if|when|if)\b'; then
        emit_warning "$rel" "$lineno" "absolute-without-boundary" "Add Exception/Unless or a scoped trigger to absolute rules."
      fi
    fi
  done < "$file"
}

lint_missing_because() {
  local file="$1"
  local rel="${file#$ROOT/}"

  while IFS=: read -r lineno text; do
    [ -n "$lineno" ] || continue
    emit_warning "$rel" "$lineno" "missing-because" "Add a short Because: clause to action-shaped rules."
  done < <(awk '
    { lines[NR]=$0 }
    END {
      for (i=1; i<=NR; i++) {
        if (lines[i] ~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/) {
          has_because = (lines[i] ~ /Because:/)
          if (lines[i] !~ /Instead/ && lines[i+1] !~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/) {
            has_because = has_because || (lines[i+1] ~ /Because:/)
          }
          if (lines[i] !~ /Instead/ &&
              lines[i+1] !~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/ &&
              lines[i+2] !~ /^[[:space:]-]*(Don'\''t|Do not)[[:space:]]/) {
            has_because = has_because || (lines[i+2] ~ /Because:/)
          }
          if (!has_because) {
          print i ":" lines[i]
          }
        }
      }
    }
  ' "$file")
}

mode_lint() {
  if [ ! -d "$ROOT" ]; then
    printf 'rule-lint: root not found: %s\n' "$ROOT" >&2
    return 0
  fi

  local file
  local files_cmd="owned_md_files"
  [ "$STRICT_KERNEL" -eq 1 ] && files_cmd="kernel_md_files"

  while IFS= read -r file; do
    [ -f "$file" ] || continue
    lint_file "$file"
  done < <($files_cmd "$ROOT" | sort -u)

  if [ "$WARN_COUNT" -eq 0 ]; then
    if [ "$STRICT_KERNEL" -eq 1 ]; then
      printf 'rule-lint strict-kernel OK: no warnings\n'
    else
      printf 'rule-lint advisory OK: no warnings\n'
    fi
  else
    if [ "$STRICT_KERNEL" -eq 1 ]; then
      printf 'rule-lint strict-kernel: %s warning(s)\n' "$WARN_COUNT"
      return 1
    else
      printf 'rule-lint advisory: %s warning(s)\n' "$WARN_COUNT"
    fi
  fi
  return 0
}

mode_self_test() {
  local tmp out
  tmp=$(mktemp -d) || return 1
  trap 'rm -rf "$tmp"' RETURN

  mkdir -p "$tmp/standards" "$tmp/skills/demo/references"
  cat > "$tmp/CLAUDE.md" <<'EOF'
Be careful with destructive ops.
You are a careful developer.
Always create a branch.
Don't run rm -rf. Instead list affected files.
Don't run git push --force. Instead wait for explicit confirmation. Because: force pushes are hard to unwind.
Always create a branch for code changes. Exception: docs-only edits.
EOF
  cat > "$tmp/standards/clean.md" <<'EOF'
Don't read `.env` files. Instead check whether the expected env var name is set. Because: secret values should not enter chat logs.
EOF
  cat > "$tmp/standards/rule-lint-allowlist.md" <<'EOF'
file: CLAUDE.md
code: vague-caution
anchor: "Be careful with destructive ops."
reason: "self-test intentional warning"
EOF
  cat > "$tmp/standards/examples.md" <<'EOF'
```text
Be careful with destructive ops.
You are a careful developer.
Always create a branch.
Don't run rm -rf.
```

<!-- rule-lint: example-start -->
Be careful with destructive ops.
You are a careful developer.
Never deploy from a dirty tree.
Don't run rm -rf.
<!-- rule-lint: example-end -->
EOF
  cat > "$tmp/skills/demo/SKILL.md" <<'EOF'
# Demo
Use when testing.
EOF
  cat > "$tmp/skills/demo/references/ref.md" <<'EOF'
Never deploy from a dirty tree.
EOF

  out=$(RULE_LINT_ROOT="$tmp" RULE_LINT_MAX_WARN=20 bash "$0" --advisory)
  if [ $? -ne 0 ]; then
    echo "FAIL: advisory mode must exit 0"
    return 1
  fi
  printf '%s\n' "$out" | grep -q 'vague-caution' || { echo "FAIL: expected vague-caution warning"; return 1; }
  printf '%s\n' "$out" | grep -q 'identity-rule' || { echo "FAIL: expected identity-rule warning"; return 1; }
  printf '%s\n' "$out" | grep -q 'absolute-without-boundary' || { echo "FAIL: expected absolute-without-boundary warning"; return 1; }
  printf '%s\n' "$out" | grep -q 'missing-because' || { echo "FAIL: expected missing-because warning"; return 1; }
  if printf '%s\n' "$out" | grep -q 'standards/examples.md'; then
    echo "FAIL: fenced code or marked anti-example block produced warnings"
    return 1
  fi
  out=$(RULE_LINT_ROOT="$tmp" RULE_LINT_MAX_WARN=20 bash "$0" --advisory --respect-allowlist)
  if printf '%s\n' "$out" | grep -Fq 'CLAUDE.md:1 [vague-caution]'; then
    echo "FAIL: allowlisted warning was not suppressed"
    return 1
  fi
  printf '%s\n' "$out" | grep -q 'identity-rule' || { echo "FAIL: allowlist suppressed unrelated warning"; return 1; }

  echo "self-test OK"
  return 0
}

mode_self_test_kernel() {
  local tmp out
  tmp=$(mktemp -d) || return 1
  trap 'rm -rf "$tmp"' RETURN

  cat > "$tmp/CLAUDE.md" <<'EOF'
Do not read secret files. Instead check whether required variable names are set. Because: secret values should not enter logs.
EOF
  out=$(RULE_LINT_ROOT="$tmp" bash "$0" --strict-kernel)
  if [ $? -ne 0 ]; then
    echo "FAIL: strict-kernel rejected clean kernel"
    printf '%s\n' "$out"
    return 1
  fi

  cat > "$tmp/CLAUDE.md" <<'EOF'
Be careful with deploys.
Always push after tests pass.
EOF
  if RULE_LINT_ROOT="$tmp" bash "$0" --strict-kernel >/tmp/rule-lint-kernel-test.out 2>&1; then
    echo "FAIL: strict-kernel accepted bad kernel"
    return 1
  fi
  grep -q 'strict-kernel' /tmp/rule-lint-kernel-test.out || { echo "FAIL: strict-kernel output missing mode label"; return 1; }

  echo "self-test-kernel OK"
  return 0
}

if [ "$#" -eq 0 ]; then
  usage
  exit 2
fi

MODE=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --advisory) MODE="lint"; STRICT_KERNEL=0 ;;
    --strict-kernel) MODE="lint"; STRICT_KERNEL=1 ;;
    --respect-allowlist) RESPECT_ALLOWLIST=1 ;;
    --self-test) MODE="self-test" ;;
    --self-test-kernel) MODE="self-test-kernel" ;;
    *) usage; exit 2 ;;
  esac
  shift
done

case "$MODE" in
  lint) mode_lint ;;
  self-test) mode_self_test ;;
  self-test-kernel) mode_self_test_kernel ;;
  *) usage; exit 2 ;;
esac
