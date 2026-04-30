# Interface Contract

Plans that change external interfaces must freeze the interface before execution.

External interfaces include:

- API routes
- CLI commands
- schemas
- hook payloads
- database schemas
- public prompt contracts
- host adapters

Required fields:

- Current behavior
- Proposed behavior
- Compatibility expectation
- Migration or rollback path
- Verification command
