# Interface Design

Use this standard when a plan step is tagged `[interface]`.

## Rule

Do not change a public contract by only checking the file you edited. Instead, identify the contract surface and the known consumers before implementation. Because: interface breakage usually appears downstream, not in the edited file.

## Contract Surface

Name the surface that changes:

- API route
- CLI flag or command output
- file format
- JSON schema
- hook payload
- skill contract
- module boundary
- database schema

## Required Plan Evidence

For interface steps, write:

- contract surface
- consumers checked
- compatibility decision: backward-compatible, breaking with migration, or internal-only
- error semantics
- boundary validation

## Stop Conditions

- Stop if consumers cannot be identified.
- Stop if compatibility is unclear.
- Stop if a breaking change lacks migration or release notes.
- Stop if error semantics are not specified.
