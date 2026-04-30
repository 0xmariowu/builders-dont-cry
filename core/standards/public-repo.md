# Public Repository Standard

Public repositories have stricter rules than private work. Public mistakes are durable because git history, package mirrors, forks, screenshots, and search indexes can keep copies.

## Identity And Private Data

- Do not include personal filesystem paths such as a concrete home directory. Instead use `$HOME`, `<repo>`, or a fixture path. Because: absolute paths reveal identity and machine structure.
- Do not include hostnames, private domains, auth files, API keys, tokens, session logs, transcripts, caches, usage logs, or MCP configuration.
- Do not put specific sensitive values into denylist or scanner config. Use generic patterns. Because: the detector can become the leak.
- Do not let test fixtures fall back to private local paths. Require explicit environment variables for external data.

## Public Release Gate

Before making a repository public or uploading a release artifact, run:

```bash
bdc release-check <repo>
```

For BDC itself, also run:

```bash
bash tests/release-artifact-scan.sh
bash tests/git-history-scan.sh
```

## Bootstrap Rule

Write public-bound repositories to public standards from the first commit. Do not develop privately and then "clean up later." Because: cleaning git history is error-prone and often misses generated files, fixtures, caches, and commit metadata.

## CI Rules

- Declare workflow permissions explicitly.
- Avoid `pull_request_target` unless the workflow truly needs base-branch secrets or write permissions.
- Do not execute code from scanned or analyzed repositories during safety scans. Use static inspection instead.
- Prefer pinned actions or a repository policy that automatically updates and reviews action versions.

## Commit And Changelog Rules

- Do not write "removed secret" or similar breadcrumbs in commit messages or changelogs. Because: it tells readers exactly what to search for in history.
- After renaming a product or project, search for the old name across tracked files and tests before release.
