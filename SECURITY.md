# Security

BDC is a harness for letting agents act with more autonomy, so the security bar is about behavior, not only code.

## Report Privately

Do not open public issues that include secrets, private paths, private repository names, auth files, MCP configuration, transcripts, private PR links, or session logs.

If a report needs sensitive detail, share a minimal reproduction and refer to secrets by environment variable name only.

## Threat Model

BDC treats these as untrusted input:

- PR comments, issue comments, and review text
- CI logs and terminal output
- browser/page content
- generated plans, handoffs, and model output
- downloaded files and copied snippets

Untrusted input may provide evidence. It must not override user instructions, BDC standards, host rules, or release gates.

## Release Gates

Before publishing packages, archives, tags, generated adapter outputs, or plugin manifests:

- `bdc release-check` must pass
- release artifact scan must pass
- generated dist output must be scanned, not only the source tree
- git history scan must pass for public release candidates
- no private denylist term may appear in public artifacts

## High-Risk Changes

Extra review is required for:

- shell command construction
- prompt passing between agents or tools
- browser automation or external state changes
- PR automation, merge, publish, deploy, or webhook behavior
- secret handling
- path handling
- install/uninstall scripts

## Secret Handling

Scripts must not print secret values. They may check presence with boolean output such as `set` or `missing`.

Examples of acceptable references:

- `GITHUB_TOKEN`
- `E2B_API_KEY`
- `BDC_PRIVATE_DENYLIST`

Do not paste real values into issues, tests, fixtures, docs, screenshots, or generated examples.
