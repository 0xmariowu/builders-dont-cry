#!/usr/bin/env bash
# public-sanitize-check.sh — narrow public/upload leak check.
#
# Hard-blocks:
#   - .env files and secrets/private-key paths
#   - private key contents
#   - explicit <home> private paths
#   - secret-looking KEY=value content
#
# Warns only:
#   - private internal codename references
#   - internal codename references

set -uo pipefail

ROOT="$(pwd)"
SCOPE="${PUBLIC_SANITIZE_SCOPE:-tracked}"
HARD_COUNT=0
WARN_COUNT=0
SECRET_ASSIGN_RE="(API[_-]?KEY|SECRET|TOKEN|PASSWORD)[A-Za-z0-9_ .-]*[:=][[:space:]]*['\\\"]?[A-Za-z0-9_./+=-]{16,}"
CODENAME_RE='private-codename-example|private notes'

usage() {
  cat >&2 <<'USAGE'
usage: public-sanitize-check.sh [--path <repo-or-dir>]
       public-sanitize-check.sh --self-test

Env:
  PUBLIC_SANITIZE_SCOPE=tracked|staged|all   default: tracked
USAGE
}

hard() {
  HARD_COUNT=$((HARD_COUNT+1))
  printf 'BLOCK %s\n' "$*"
}

warn() {
  WARN_COUNT=$((WARN_COUNT+1))
  printf 'WARN %s\n' "$*"
}

is_text_file() {
  local file="$1"
  grep -Iq . "$file" 2>/dev/null
}

path_hard_reason() {
  local rel="$1"
  local base="${rel##*/}"

  case "$base" in
    .env|.env.*|id_rsa|id_ed25519|*.pem|*.key)
      printf 'sensitive filename'
      return 0
      ;;
  esac

  case "$rel" in
    secrets/*|*/secrets/*|private/*|*/private/*)
      printf 'sensitive directory'
      return 0
      ;;
  esac

  return 1
}

scan_file() {
  local rel="$1"
  local abs="$ROOT/$rel"
  local reason match

  [ -f "$abs" ] || return 0

  reason=$(path_hard_reason "$rel" || true)
  if [ -n "$reason" ]; then
    hard "$rel: $reason"
  fi

  is_text_file "$abs" || return 0

  match=$(grep -En 'BEGIN (RSA |OPENSSH |EC |DSA )?PRIVATE KEY' "$abs" 2>/dev/null | head -1 || true)
  [ -n "$match" ] && hard "$rel:$match: private key content"

  match=$(grep -Fn '<home>/' "$abs" 2>/dev/null | head -1 || true)
  [ -n "$match" ] && hard "$rel:$match: explicit private path"

  match=$(grep -Ein "$SECRET_ASSIGN_RE" "$abs" 2>/dev/null | head -1 || true)
  [ -n "$match" ] && hard "$rel:$match: secret-looking assignment"

  match=$(grep -Ein "$CODENAME_RE" "$abs" 2>/dev/null | head -1 || true)
  [ -n "$match" ] && warn "$rel:$match: private/internal reference"
}

file_list() {
  if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    case "$SCOPE" in
      staged)
        git -C "$ROOT" diff --cached --name-only -z
        return
        ;;
      tracked)
        git -C "$ROOT" ls-files -z
        return
        ;;
      all) ;;
      *)
        printf 'public-sanitize-check: invalid PUBLIC_SANITIZE_SCOPE=%s\n' "$SCOPE" >&2
        return 2
        ;;
    esac
  fi

  ( cd "$ROOT" && find . -type f \
      -not -path './.git/*' \
      -not -path './node_modules/*' \
      -not -path './venv/*' \
      -not -path './.venv/*' \
      -print0 )
}

mode_check() {
  if [ ! -d "$ROOT" ]; then
    printf 'public-sanitize-check: path not found: %s\n' "$ROOT" >&2
    return 2
  fi

  local rel
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    rel="${rel#./}"
    scan_file "$rel"
  done < <(file_list)

  if [ "$HARD_COUNT" -gt 0 ]; then
    printf 'public-sanitize-check: BLOCK (%s hard, %s warning)\n' "$HARD_COUNT" "$WARN_COUNT"
    return 1
  fi

  if [ "$WARN_COUNT" -gt 0 ]; then
    printf 'public-sanitize-check: OK with %s warning(s)\n' "$WARN_COUNT"
  else
    printf 'public-sanitize-check: OK\n'
  fi
  return 0
}

run_fixture() {
  local name="$1" expected="$2"
  shift 2
  local dir="$1"
  local marker="${2:-public-sanitize-check:}"
  local out rc

  out=$(PUBLIC_SANITIZE_SCOPE=all bash "$0" --path "$dir" 2>&1)
  rc=$?
  if [ "$expected" = "pass" ] && [ "$rc" -ne 0 ]; then
    printf 'FAIL %s: expected pass, got rc=%s\n%s\n' "$name" "$rc" "$out"
    return 1
  fi
  if [ "$expected" = "fail" ] && [ "$rc" -eq 0 ]; then
    printf 'FAIL %s: expected fail, got rc=0\n%s\n' "$name" "$out"
    return 1
  fi
  printf '%s\n' "$out" | grep -q "$marker" || {
    printf 'FAIL %s: expected output marker %s\n%s\n' "$name" "$marker" "$out"
    return 1
  }
  return 0
}

mode_self_test() {
  local tmp
  tmp=$(mktemp -d) || return 1
  trap 'rm -rf "$tmp"' RETURN

  mkdir -p "$tmp/clean" "$tmp/env" "$tmp/path/docs" "$tmp/secret/docs" "$tmp/key/docs" "$tmp/warn/docs"
  printf 'hello\n' > "$tmp/clean/README.md"
  printf 'TOKEN=1234567890abcdef\n' > "$tmp/env/.env"
  printf 'see <home>/private/file\n' > "$tmp/path/docs/path.md"
  printf 'API_KEY=1234567890abcdef1234\n' > "$tmp/secret/docs/secret.md"
  printf -- '%s%s%s\nabc\n' '-----BEGIN ' 'OPENSSH PRIVATE' ' KEY-----' > "$tmp/key/docs/key.md"
  printf 'BDC note mentions kalami\n' > "$tmp/warn/docs/warn.md"

  run_fixture clean pass "$tmp/clean" "public-sanitize-check: OK" || return 1
  run_fixture env fail "$tmp/env" "BLOCK" || return 1
  run_fixture private-path fail "$tmp/path" "explicit private path" || return 1
  run_fixture secret-looking fail "$tmp/secret" "secret-looking assignment" || return 1
  run_fixture private-key fail "$tmp/key" "private key content" || return 1
  run_fixture warnings pass "$tmp/warn" "WARN" || return 1

  echo "self-test OK"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --path)
      ROOT="$2"
      shift 2
      ;;
    --self-test)
      mode_self_test
      exit $?
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage
      exit 2
      ;;
  esac
done

mode_check
