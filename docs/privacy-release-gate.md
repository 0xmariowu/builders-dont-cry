# Privacy Release Gate

BDC must be safe to publish from the first commit.

The public repository must not contain:

- private paths
- private project names
- auth files
- MCP configuration
- session history
- cache
- transcripts
- usage logs
- real PR, issue, or run URLs
- token-like strings
- private denylist entries

`bdc release-check` scans source, docs, examples, tests, generated output, and archives before release.

Maintainers can provide a private denylist without committing it:

```bash
BDC_PRIVATE_DENYLIST=/path/to/private-denylist.txt tests/release-artifact-scan.sh
```

That same denylist is applied to source, generated dist, release archive, and the fresh release history.

The checker is intentionally conservative. False positives should be handled with explicit allowlist entries in public-safe fixtures, not by weakening the scan.
