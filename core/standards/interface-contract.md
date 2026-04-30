# Interface Contract

Use this standard when a plan changes an external or cross-module contract.

## Contract

Do not change a public contract by only checking the file you edited. Instead, identify the contract surface and known consumers before implementation. Because: interface breakage usually appears downstream, not in the edited file.

## Contract Surfaces

External or shared interfaces include:

- API routes
- CLI commands and flags
- command output formats
- JSON schemas
- hook payloads
- database schemas
- public prompt or skill contracts
- host adapters
- module boundaries used by multiple files

## Required Plan Fields

Plans that change an interface need:

- Current behavior
- Proposed behavior
- Compatibility expectation
- Migration or rollback path
- Verification command

## Consumer Check

Before execution, identify:

- direct callers
- tests that encode the contract
- docs or examples that users follow
- generated files or schemas that must be rebuilt
- backward compatibility expectations

## Stop Conditions

- Stop if consumers cannot be identified.
- Stop if compatibility is unclear.
- Stop if a breaking change lacks migration or rollback.
- Stop if error semantics are not specified.
- Stop if no verification command can prove the contract.

## Runtime Gate

Use:

```bash
bdc plan interface-check <plan>
```
