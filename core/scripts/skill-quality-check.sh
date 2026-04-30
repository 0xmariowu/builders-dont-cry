#!/usr/bin/env bash
# skill-quality-check.sh — hard quality gate for owned Claude Code skills.
#
# Checks:
#   1. Official-compatible frontmatter for owned skills.
#   2. Zero rule-lint warnings under skills/.
#
# Standards-layer rule-lint remains advisory in framework-health.

set -u

ROOT="${RULE_LINT_ROOT:-${BDC_HOME:-$HOME/.bdc}}"
SKILLS_DIR="${SKILLS_DIR:-$ROOT/skills}"
REPO_ROOT="${REPO_ROOT:-$ROOT}"
FRONTMATTER_LINTER="${FRONTMATTER_LINTER:-${BDC_HOME:-$HOME/.bdc}/scripts/skill-frontmatter-lint.sh}"
RULE_LINTER="${RULE_LINTER:-${BDC_HOME:-$HOME/.bdc}/scripts/rule-lint.sh}"

usage() {
  cat >&2 <<'USAGE'
usage: skill-quality-check.sh
       skill-quality-check.sh --self-test
USAGE
}

run_check() {
  local out skill_warnings

  SKILLS_DIR="$SKILLS_DIR" REPO_ROOT="$REPO_ROOT" bash "$FRONTMATTER_LINTER" --owned-only || return 1

  out=$(RULE_LINT_ROOT="$ROOT" RULE_LINT_MAX_WARN=1000 bash "$RULE_LINTER" --advisory)
  skill_warnings=$(printf '%s\n' "$out" | grep '^WARN skills/' || true)
  if [ -n "$skill_warnings" ]; then
    printf '%s\n' "$skill_warnings" >&2
    printf 'skill-quality-check FAIL: skill-layer rule-lint warnings found\n' >&2
    return 1
  fi

  echo "skill-quality-check OK"
}

self_test() {
  local tmp rc=0
  tmp=$(mktemp -d) || return 1
  trap "rm -rf '$tmp'" EXIT

  mkdir -p "$tmp/skills/good" "$tmp/skills/bad"
  cat > "$tmp/skills/good/SKILL.md" <<'EOF'
---
name: good
description: Use when the user asks for a self-test skill with valid trigger-focused frontmatter and clean rule-writing.
---

# Good

Do the requested self-test action. Because: the fixture needs one clean action-shaped rule.
EOF

  cat > "$tmp/skills/bad/SKILL.md" <<'EOF'
---
name: bad
description: Use when the user asks for a self-test skill that should fail rule-writing quality.
---

# Bad

Do not skip verification.
EOF

  if SKILLS_DIR="$tmp/skills" REPO_ROOT="$tmp" RULE_LINT_ROOT="$tmp" "$0" >/dev/null 2>&1; then
    echo "[self-test] FAIL: bad skill warning was accepted"
    rc=1
  else
    echo "[self-test] OK: bad skill warning rejected"
  fi

  rm -rf "$tmp/skills/bad"
  if SKILLS_DIR="$tmp/skills" REPO_ROOT="$tmp" RULE_LINT_ROOT="$tmp" "$0" >/dev/null; then
    echo "[self-test] OK: clean skill set accepted"
  else
    echo "[self-test] FAIL: clean skill set rejected"
    rc=1
  fi

  return "$rc"
}

case "${1:-}" in
  --self-test)
    self_test
    ;;
  "")
    run_check
    ;;
  *)
    usage
    exit 2
    ;;
esac
