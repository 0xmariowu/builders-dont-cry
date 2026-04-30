#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cd "$tmp"
git init -q
git config user.email "bdc@example.com"
git config user.name "BDC Test"
printf '# fixture\n' > README.md
git add README.md
git commit -q -m init

cat > plan.md <<PLAN
# Autoloop Fixture Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $tmp

## Goal

Exercise the bounded autoloop runtime.

## Background & Judgment

Frozen decisions: shell fixture only.

Deferred decisions: none.

## Assumptions

- The fixture runs in an isolated temporary git repository.

## Alternatives Considered

- Use an existing repository file. Rejected because this fixture should be isolated.

## Task Sizing

| Step | Size |
|---|---|
| F001.S1 | XS |

## Delivery Plan

- Single fixture phase.

## Commit Policy

- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions

- Autoloop output exists.

## Falsification / Stop Conditions

- Stop if shell fixture writes outside the worktree.

## Per-step expected_files

| Step | Files |
|---|---|
| F001.S1 | \`["examples/autoloop.txt"]\` |

## Per-step oracle_source

| Step | Source |
|---|---|
| F001.S1 | \`README.md fixture contract\` |

## Per-step stop conditions

| Step | Stop condition |
|---|---|
| F001.S1 | \`Stop if shell fixture writes outside the worktree.\` |

## Features

### F001: Fixture — todo

#### Steps

- [ ] F001.S1 Create autoloop output. Run: \`mkdir -p examples && printf ok > examples/autoloop.txt\` ← verify: \`test -f examples/autoloop.txt\` — docs

## Decision Log

- 2026-04-30: Keep the autoloop fixture public-safe and local.

## Open Questions

- None.
PLAN

"$ROOT/bin/bdc" plan review --plan "$tmp/plan.md" --verdict APPROVE >/dev/null
"$ROOT/bin/bdc" autoloop --plan "$tmp/plan.md" --allow-run >/tmp/bdc-autoloop.out
test -f "$tmp/examples/autoloop.txt"
grep -q -- "- \\[x\\] F001.S1" "$tmp/plan.md"
test -s "$tmp/.bdc/evidence/autoloop.jsonl"

if "$ROOT/bin/bdc" autoloop --plan "$tmp/plan.md" >/tmp/bdc-autoloop-second.out; then
  grep -q "no unchecked steps" /tmp/bdc-autoloop-second.out
else
  printf 'autoloop fixture: second run should be a clean no-op\n' >&2
  exit 1
fi

printf 'autoloop-executor-loop: ok\n'
