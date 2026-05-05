#!/usr/bin/env bash
set -u

CORE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$CORE_ROOT/.." && pwd)"
STANDARD="${CROSS_HOST_KERNEL:-$CORE_ROOT/standards/cross-host-kernel.md}"
CLAUDE_FILE="${CLAUDE_KERNEL:-$REPO_ROOT/adapters/claude-code/CLAUDE.md}"
CODEX_FILE="${CODEX_AGENTS:-$REPO_ROOT/adapters/codex/AGENTS.md}"

usage() {
  cat <<'EOF'
Usage: cross-host-rule-check.sh [--host claude|codex] [--self-test]

Checks that host runtime projection files contain every shared-anchor block
declared in standards/cross-host-kernel.md.
EOF
}

trim() {
  local value="$*"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

extract_anchors() {
  awk -F'|' '
    /^\|[[:space:]]*anchor:[a-z0-9-]+[[:space:]]*\|/ {
      id=$2
      claims=$4
      gsub(/^[[:space:]]*anchor:/, "", id)
      gsub(/[[:space:]]*$/, "", id)
      gsub(/^[[:space:]]*/, "", claims)
      gsub(/[[:space:]]*$/, "", claims)
      print id "\t" claims
    }
  ' "$STANDARD"
}

anchor_block() {
  local file="$1"
  local id="$2"
  awk -v id="$id" '
    $0 == "<!-- shared-anchor:" id " -->" { inside=1; next }
    $0 == "<!-- /shared-anchor:" id " -->" { inside=0; next }
    inside { print }
  ' "$file"
}

host_file() {
  case "$1" in
    claude) printf '%s\n' "$CLAUDE_FILE" ;;
    codex) printf '%s\n' "$CODEX_FILE" ;;
    *) return 1 ;;
  esac
}

check_host() {
  local host="$1"
  local file
  file="$(host_file "$host")" || {
    echo "cross-host-rule-check FAIL: unknown host '$host'" >&2
    return 2
  }

  if [ ! -f "$STANDARD" ]; then
    echo "cross-host-rule-check FAIL: missing standard: $STANDARD" >&2
    return 2
  fi
  if [ ! -f "$file" ]; then
    echo "cross-host-rule-check FAIL: missing host file: $file" >&2
    return 2
  fi

  local anchors
  anchors="$(extract_anchors)"
  if [ -z "$anchors" ]; then
    echo "cross-host-rule-check FAIL: no anchors found in $STANDARD" >&2
    return 2
  fi

  local failures=0
  while IFS=$'\t' read -r id claims; do
    [ -n "$id" ] || continue

    local open close block
    open="$(grep -Fxc -- "<!-- shared-anchor:$id -->" "$file" || true)"
    close="$(grep -Fxc -- "<!-- /shared-anchor:$id -->" "$file" || true)"
    if [ "$open" -ne 1 ] || [ "$close" -ne 1 ]; then
      echo "cross-host-rule-check FAIL: host=$host anchor=$id marker_count open=$open close=$close" >&2
      failures=$((failures + 1))
      continue
    fi

    block="$(anchor_block "$file" "$id")"
    IFS=';' read -r -a claim_list <<< "$claims"
    local claim
    for claim in "${claim_list[@]}"; do
      claim="$(trim "$claim")"
      [ -n "$claim" ] || continue
      if ! printf '%s\n' "$block" | grep -Fqi -- "$claim"; then
        echo "cross-host-rule-check FAIL: host=$host anchor=$id missing_claim=$claim" >&2
        failures=$((failures + 1))
      fi
    done
  done <<< "$anchors"

  if [ "$failures" -ne 0 ]; then
    echo "cross-host-rule-check drift_count=$failures host=$host" >&2
    echo "fallback trigger: reconsider compiler if the same anchor drifts after two manual sync attempts, or if three drift failures occur within seven days." >&2
    return 1
  fi

  echo "cross-host-rule-check OK: host=$host"
}

self_test() {
  local tmp
  tmp="$(mktemp -d)"

  cat > "$tmp/standard.md" <<'EOF'
# Fixture

## Shared anchors

| id | topic | required claims |
|---|---|---|
| anchor:language | Language | Chinese; English |
| anchor:safety | Safety | irreversible; main |
EOF

  cat > "$tmp/claude.md" <<'EOF'
<!-- shared-anchor:language -->
Use Chinese in chat and English in code.
<!-- /shared-anchor:language -->
<!-- shared-anchor:safety -->
Do not run irreversible operations or push to main without review.
<!-- /shared-anchor:safety -->
EOF

  cat > "$tmp/codex.md" <<'EOF'
<!-- shared-anchor:language -->
Use Chinese in chat and English in code.
<!-- /shared-anchor:language -->
<!-- shared-anchor:safety -->
Do not run irreversible operations or push to main without review.
<!-- /shared-anchor:safety -->
EOF

  CROSS_HOST_KERNEL="$tmp/standard.md" CLAUDE_KERNEL="$tmp/claude.md" CODEX_AGENTS="$tmp/codex.md" bash "$0" --host claude >/dev/null
  CROSS_HOST_KERNEL="$tmp/standard.md" CLAUDE_KERNEL="$tmp/claude.md" CODEX_AGENTS="$tmp/codex.md" bash "$0" --host codex >/dev/null

  sed '/irreversible/d' "$tmp/codex.md" > "$tmp/codex-bad.md"
  if CROSS_HOST_KERNEL="$tmp/standard.md" CLAUDE_KERNEL="$tmp/claude.md" CODEX_AGENTS="$tmp/codex-bad.md" bash "$0" --host codex >/dev/null 2>&1; then
    echo "cross-host-rule-check self-test FAIL: missing claim was not detected" >&2
    rm -rf "$tmp"
    return 1
  fi

  rm -rf "$tmp"
  echo "cross-host-rule-check self-test OK"
}

main() {
  local host="all"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --host)
        [ "$#" -ge 2 ] || { usage >&2; return 2; }
        host="$2"
        shift 2
        ;;
      --self-test)
        self_test
        return $?
        ;;
      -h|--help)
        usage
        return 0
        ;;
      *)
        usage >&2
        return 2
        ;;
    esac
  done

  case "$host" in
    claude|codex)
      check_host "$host"
      ;;
    all)
      check_host claude
      local claude_status=$?
      check_host codex
      local codex_status=$?
      [ "$claude_status" -eq 0 ] && [ "$codex_status" -eq 0 ]
      ;;
    *)
      echo "cross-host-rule-check FAIL: unknown host '$host'" >&2
      return 2
      ;;
  esac
}

main "$@"
