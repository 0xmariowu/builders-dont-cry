# Cross-Host Kernel

This standard is the source of truth for behavior shared by Claude Code and Codex.

## Shared rule contract

Claude Code and Codex load different runtime files:

- Claude Code loads `${BDC_HOME:-$HOME/.bdc}/CLAUDE.md`.
- Codex loads `<codex-home>/AGENTS.md`.

Those host files are runtime projections of this standard. They must restate each required shared anchor because neither host automatically loads this file during normal operation.

## Shared anchors

The `id` column is stable. Do not rename an id unless both host projections and `scripts/cross-host-rule-check.sh` are updated in the same plan.

| id | topic | required claims |
|---|---|---|
| anchor:language | Language | Chinese; English; Preserve source text |
| anchor:tone | Tone | direct; challenge; builder |
| anchor:intent | Intent handling | look; do; execute |
| anchor:safety | Safety | irreversible; confirmation; main |
| anchor:planning | Planning | 3+; verify; stop |
| anchor:evidence | Evidence | evidence; commands; tests |
| anchor:filesystem | Filesystem hygiene | <home>; ~/Projects; /tmp |
| anchor:secrets | Secrets | secret; environment variable; printenv |

## Projection contract

Each host file must wrap the projection for every shared anchor in explicit comments:

```markdown
<!-- shared-anchor:language -->
... host-specific wording that preserves the required claims ...
<!-- /shared-anchor:language -->
```

The projection can use host-native wording. It does not need to copy this standard verbatim.

Do not rely on a pointer alone. Instead, project the required claims into each host file. Because: runtime agents only receive their host kernel.

Do not put host-specific rules in shared anchors. Instead, keep host-specific rules outside anchor blocks or in explicit host-only blocks. Because: shared anchors must stay portable across Claude Code and Codex.

## Host-specific rules

Claude Code owns rules for Claude-specific skills, hooks, settings, memory loading, and BDC commands.

Codex owns rules for Codex-specific plugins, AGENTS loading, local execution style, and Codex-only tool behavior.

Host-specific blocks may use explicit markers when useful:

```markdown
<!-- host:claude-only -->
... Claude Code only ...
<!-- /host:claude-only -->
```

Codex projections must not contain `host:claude-only` blocks.

## Drift check

`scripts/cross-host-rule-check.sh` reads the `Shared anchors` table, then checks that each host projection contains a matching `shared-anchor:<id>` block and the required claims inside that block.

The script must not hardcode the anchor list. It may hardcode the table format owned by this standard.

## Fallback trigger

No compiler is used in this pass.

Reopen the compiler evaluation when either condition is true:

- The same anchor drifts after two manual sync attempts.
- Any three drift failures occur within seven days.

Until a fallback trigger fires, prefer explicit projection blocks and drift detection over generated host files.
