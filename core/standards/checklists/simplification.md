# Simplification Checklist

Local the builder harness overlay. Use with `[simplify-required]`, broad refactors, complexity reduction, or post-feature cleanup.

## Scope Rule

Simplify what the task touched first. Avoid drive-by refactors unless the plan explicitly includes them.

## Rule of 500

If a refactor would touch more than 500 lines, do not perform it by manual edits.

Instead:

1. Write an automation plan: codemod, AST transform, project-native rename, or controlled `sed` / `perl`.
2. Run a dry-run or affected-file preview.
3. Review a sample diff before applying broadly.
4. Run verify.
5. Prove old symbols or patterns are gone where intended using grep, tests, or typecheck.

Exception: pure deletion or generated output may exceed 500 lines if the reviewer only needs to verify intent.

## Signals

Consider simplifying when you see:

- nesting of 3+ levels
- function over roughly 50 lines
- duplicate 5+ line blocks
- wrapper that adds no behavior
- generic names that hide intent
- feature work mixed with broad refactor

## Stop Conditions

- Stop if simplification changes behavior without tests.
- Stop if the refactor crosses unrelated feature boundaries.
- Stop if a manual edit sequence is larger than the reviewer can audit.
