# Source-Driven Development

Use this standard when a step depends on a package, API, schema, framework, CLI, host hook, or existing project behavior.

## Contract

Do not implement source-dependent behavior from memory when current source or official docs are available. Instead, read the nearest current source before implementation. Because: framework APIs, host behavior, and package contracts drift faster than model memory.

## Acceptable Sources

- local source file
- local type definition
- test fixture
- official documentation for the exact version
- release note or migration guide
- existing project usage
- issue, bug report, or user-provided spec

Invalid sources:

- empty
- `none`
- `TBD`
- inferred from implementation
- the implementing agent's memory

## Required Plan Evidence

For source-driven coding or test steps, the plan should include:

- version source when version matters
- docs URL or local file path
- existing project usage checked
- conflict decision, if docs and local usage disagree
- oracle source for expected behavior

## Process

1. Identify the dependency or behavior surface.
2. Identify the installed version or current project implementation.
3. Read the nearest current source.
4. Record the source in `oracle_source`, source-driven checks, or step evidence.
5. Implement only after the expected behavior is anchored.

## Stop Conditions

- Stop if version-specific behavior matters and the version cannot be identified.
- Stop if docs contradict project usage and no owner or plan decision exists.
- Stop if the expected output is invented without an oracle source.
- Stop if the only source is the implementing agent's judgment.

## Runtime Gate

Use:

```bash
bdc plan source-check <plan>
```
