# Migration Checklist

Local the builder harness overlay. Use with `[deprecation]`, schema changes, file-format changes, data moves, or backward-compatibility work.

## Required Questions

- What old format, API, command, or behavior must remain readable?
- What is the rollback or restore path?
- Is there a fixture for the old format?
- Does the plan name all consumers that read the changed shape?
- Does the verify command test both old and new paths when compatibility matters?

## Stop Conditions

- Stop if no old-format fixture exists and compatibility is required.
- Stop if rollback depends on manually reconstructing lost data.
- Stop if the migration touches secrets, private data, or irreversible external state without an explicit safety gate.

## Evidence

Prefer:

- old fixture loads successfully
- new fixture writes successfully
- roundtrip test passes
- one-shot migration script has dry-run output
- post-migration grep proves old identifiers are gone where intended
