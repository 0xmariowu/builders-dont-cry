# Release Definition

BDC is releasable only when retained harness parity is proven and public artifacts are clean.

## Release-Complete Means

Every retained capability has:

- a public-safe capability matrix row
- `implemented`, `abstracted`, or host-limited `degraded` status
- a public artifact path
- a runtime, schema, adapter, or executable gate
- a fixture
- a required test suite entry
- explicit privacy notes
- explicit host behavior for Claude Code, Codex, and Cursor

## Blocking Statuses

Release is blocked when any retained release-blocking capability is:

- `missing`
- `partial`
- `docs_only`

Excluded capabilities are not blockers, but they must appear in `docs/exclusions.md`.

## Required Gates

Release requires:

- capability matrix parity check
- private inventory reconciliation by a maintainer
- local smoke test success
- dist build success
- source, generated dist, release archive, and release history privacy scan
- e2b maintainer validation success
- reviewer approval
- explicit owner approval to publish

Normal user install must not require e2b, cloud sandboxes, private credentials, private host files, or maintainer-only denylist material.

## Artifact Scope

Scan all public release surfaces:

- repository source
- generated Claude Code package
- generated Codex package
- generated Cursor rules package
- project installer bundle
- release archive
- fresh public git history

The source tree passing is not enough. Generated output can reintroduce private or low-quality artifacts.

## Evidence

A release candidate should attach:

```text
tests/smoke.sh: pass
tests/dist-build.sh: pass
tests/release-artifact-scan.sh: pass
tests/parity-matrix.sh --no-missing --no-partial: pass
tests/e2b/run-all.sh: pass
reviewer verdict: approve
```

If any check is skipped, the release note must say why and whether it blocks publishing.
