# Install Contract

Default install:

```bash
git clone --branch v0.1.0 --depth 1 https://github.com/0xmariowu/builders-dont-cry ~/.bdc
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
- Claude Code project hooks are installed into `.claude/settings.json` by default.
- `--no-claude-hooks` installs only the CLI runtime and projection files.
- Uninstall removes only BDC-managed symlinks, Cursor rule files, and marker blocks.
- Existing non-managed `bdc` commands are never overwritten.

Install creates or updates:

- `.bdc/config.yaml`
- `.bdc/bin/bdc` project shim when needed
- host projections for detected hosts
- project-local Claude Code commands, skills, and agents
- project-local Codex skills and projected agents
- Claude Code hooks for session start, prompt submit, pre-tool, post-tool, and pre-compact events. Session-end lesson capture is intentionally not part of public BDC.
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

- Claude Code: <https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-claude-code.tar.gz>
- Codex: <https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-codex.tar.gz>
- Cursor: <https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-cursor.tar.gz>
- Project runtime: <https://github.com/0xmariowu/builders-dont-cry/releases/download/v0.1.0/builders-dont-cry-v0.1.0-project.tar.gz>

To rebuild them locally:

```bash
bdc build-dist
```

Builds:

- `dist/claude-code/` with `.claude-plugin`, commands, skills, agents, hooks, and `CLAUDE.md`
- `dist/codex/` with `.codex-plugin`, skills, agents, and `AGENTS.md`
- `dist/cursor/` with `.cursor/rules/bdc.mdc`
- `dist/project/` with the shared CLI runtime
