# Install Contract

Default install:

```bash
git clone https://github.com/<org>/builders-dont-cry ~/.bdc
~/.bdc/install.sh --target auto --scope project --dry-run
~/.bdc/install.sh --target auto --scope project
```

Rules:

- Default scope is project.
- Default project scope does not write user-global commands.
- User/global command install requires dry-run and an explicit `--confirm-user` or `--link` flag.
- Existing host files are not overwritten.
- Host files use `BEGIN BDC` and `END BDC` marker blocks.
- If a host file has no BDC marker block, install appends a marked BDC block and preserves existing content.
- Uninstall removes only BDC-managed symlinks, Cursor rule files, and marker blocks.
- Existing non-managed `bdc` commands are never overwritten.

Install creates or updates:

- `.bdc/config.yaml`
- `.bdc/bin/bdc` project shim when needed
- host projections for detected hosts
- local state directories, all gitignored by default

Optional global command:

```bash
~/.bdc/install.sh --target auto --scope project --link
```

User scope:

```bash
~/.bdc/install.sh --target auto --scope user --dry-run
~/.bdc/install.sh --target auto --scope user --confirm-user
```

Distribution packages:

```bash
bdc build-dist
```

Builds:

- `dist/claude-code/` with `.claude-plugin`, commands, skills, and `CLAUDE.md`
- `dist/codex/` with `.codex-plugin`, skills, and `AGENTS.md`
- `dist/cursor/` with `.cursor/rules/bdc.mdc`
- `dist/project/` with the shared CLI runtime
