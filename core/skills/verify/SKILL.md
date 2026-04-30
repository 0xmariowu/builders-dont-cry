---
name: verify
description: Use to independently review completed work against plan, evidence, scope, and safety before ship.
---

# verify

## Contract

Review completed work before shipping.

Every verdict must include `Verified HEAD` when inside a git repository.

## Deep Mode

Deep mode uses read-only specialist reviewers:

- verify-code-reviewer
- verify-test-engineer
- verify-security-auditor

Any write attempt in deep mode is a failure.

Runtime gate:

```bash
bdc verify --deep
```

The command writes the main verdict plus read-only subreports under `.bdc/evidence/verify/subreports/`.
