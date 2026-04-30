# Contributing

BDC is a proof-driven harness. A contribution is not complete because the text sounds right. It needs evidence that the harness behavior still holds.

## Contribution Contract

Every behavior change should explain:

- the builder pain it addresses
- the BDC capability it changes
- the host adapters affected
- the verification command or fixture added
- the privacy boundary considered

## What To Change

Prefer small, focused changes:

- one skill behavior
- one standard
- one script or hook
- one adapter projection
- one release gate

If a change crosses several layers, split it into phases and keep each phase independently verifiable.

## Required Checks

Run the narrowest relevant checks plus the smoke suite:

```bash
bash tests/smoke.sh
bash tests/release-artifact-scan.sh
```

For skill or rule changes, also run:

```bash
python3 core/scripts/skill-doc-lint.py
bash core/scripts/rule-lint.sh core/standards core/skills
```

For adapter or plugin changes, build and validate dist output:

```bash
bash tests/dist-build.sh
```

## Privacy Rules

Do not include:

- private logs
- local absolute paths
- private repository names
- real PR, issue, or run URLs
- auth files
- MCP configuration
- cache files
- transcripts
- usage logs

Fixtures should be synthetic. If a real failure inspired a test, rewrite it into a public-safe example.

## Documentation Rules

Docs should be usable by an indie AI builder and executable by an agent. Avoid empty best-practice text.

A BDC doc should usually include:

- contract
- when to use
- required output or artifact
- evidence requirements
- stop conditions
- verification

## Pull Request Standard

A good PR answers:

- What changed?
- Why does the builder need it?
- What evidence proves it works?
- What privacy or release risk did you check?
- Which retained harness capability does it preserve or improve?
