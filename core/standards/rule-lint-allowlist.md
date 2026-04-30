# Rule Lint Allowlist

This file documents intentional warning policy for `scripts/rule-lint.sh`.

An allowlist entry is for an intentional warning that should remain visible in source text but should not count against strict kernel health.

It is not a cleanup shortcut.

## When Allowed

Use an allowlist entry only when one of these is true:

- The warning appears inside a teaching example where the anti-pattern must remain readable.
- The warning appears inside a quoted incident or historical lesson.
- The warning appears in legacy text that is intentionally retained until a separate migration plan.
- Editing the source text would make the document less clear than a documented exception.

Do not use the allowlist for live executable rules that could be rewritten cleanly. Instead, fix the rule. Because: allowlists should document intentional examples, not hide poor live rules.

## Entry Format

Use stable fields. Line optional metadata is allowed, but line numbers must not be the primary key.

```text
file: standards/example.md
code: vague-caution
anchor: "quoted phrase or nearby heading"
reason: "why this warning is intentional"
line optional: 42
expires optional: 2026-05-15
```

Required fields:

- `file`
- `code`
- `anchor`
- `reason`

Optional fields:

- `line optional`
- `expires optional`

## Rules

Do not add an allowlist row without a reason. Instead, either rewrite the source rule or document why the warning is intentional. Because: unexplained suppressions turn lint into theater.

Do not use line number as the identity. Instead, match by file, warning code, and anchor text. Because: nearby doc edits shift line numbers.

Do not allowlist a kernel warning unless the warning is an example or quoted incident. Instead, fix live kernel rules. Because: the always-on kernel must stay short and unambiguous.

## Current Entries

No current entries.
