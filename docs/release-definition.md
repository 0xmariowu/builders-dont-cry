# Release Definition

BDC is not releasable until retained harness parity is proven.

Release-complete means every retained capability has:

- a public-safe capability matrix row
- `implemented`, `abstracted`, or host-limited `degraded` status
- a public artifact path
- a runtime, schema, adapter, or executable gate
- a fixture
- a required test suite entry
- explicit privacy notes
- explicit host behavior for Claude Code, Codex, and Cursor

Release is blocked when any retained release-blocking capability is:

- `missing`
- `partial`
- `docs_only`

Release also requires:

- private inventory reconciliation by a maintainer
- local release gate success
- e2b maintainer validation success
- privacy scan over source, generated dist, release archive, and release history
- reviewer approval
- explicit owner approval to publish

Normal user install must not require e2b, cloud sandboxes, private credentials, or private host files.
