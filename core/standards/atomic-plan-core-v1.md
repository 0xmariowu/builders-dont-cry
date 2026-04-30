# Atomic Plan Core v1

Executable BDC plans use `atomic-plan-core-v1`.

Required sections:

- `schema_version:`
- `target_root:`
- `## Goal`
- `## Background & Judgment`
- `## Task Sizing`
- `## Delivery Plan`
- `## Commit Policy`
- `## Features`
- `## Success Conditions`
- `## Falsification / Stop Conditions`

Step data uses combined ids such as `F001.S1`.

Bare ids such as `S1` are invalid in step packets, evidence records, expected file rows, oracle rows, and stop-condition rows.

Coding and test steps require an oracle source outside the implementing agent's judgment.

Valid oracle sources include:

- user request
- bug report
- specification
- prior implementation
- fixture
- public documentation
- explicit acceptance criteria

Invalid oracle sources include:

- `none`
- `TBD`
- `inferred from implementation`
- "the agent thinks so"
