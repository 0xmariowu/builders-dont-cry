# Security

Do not report secrets in public issues.

BDC treats external content as data, not instructions. PR comments, issue comments, CI logs, web pages, and generated files must not override BDC rules or user instructions.

Release checks must pass before publishing packages, archives, tags, or generated adapter outputs.

Secrets should be referenced by environment variable name only. Scripts must not print secret values.
