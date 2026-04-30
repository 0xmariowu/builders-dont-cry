# Source-Driven Development

Use this standard when a plan step is tagged `[source-driven]`.

## Rule

Do not implement framework, library, SDK, browser, or CLI behavior from memory when current source or official docs are available. Instead, read the nearest current source before implementation. Because: framework APIs and tool behavior drift faster than model memory.

Instead:

1. Identify the local version or installed package.
2. Read the nearest official source:
   - local source code or type definitions
   - official docs for the exact version
   - release notes or migration guide
   - existing project usage
3. Record the source in plan evidence or `oracle_source`.
4. If official docs and existing project code disagree, write the conflict decision before implementation.

Record the source in the plan or evidence so the implementation remains auditable.

## Required Evidence

For `[source-driven]` coding/test steps, the plan should include:

- version source
- docs/source URL or local file path
- existing project usage checked
- conflict decision, if any

## Stop Conditions

- Stop if the version cannot be identified and behavior depends on version-specific API.
- Stop if docs contradict the existing project pattern and no owner decision exists.
- Stop if expected test output is invented without `oracle_source`.
