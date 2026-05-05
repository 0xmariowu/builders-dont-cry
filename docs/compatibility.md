# Compatibility

BDC has one core contract and host-specific projections. The user should get the same product workflow on Claude Code, Codex, and Cursor even when the host UI differs.

## Support Matrix

| Capability | Claude Code | Codex | Cursor |
|---|---|---|---|
| Skills | native/package | plugin skills | rules plus CLI |
| Commands | `.claude/commands` dist | CLI projection | CLI/manual |
| Hooks | native installed hooks | runtime-dependent | CLI/manual |
| Agents | native specialist agents | projected specialist agents | CLI-assisted |
| Progress dashboard | native task/todo target | CLI snapshot | CLI snapshot |
| Autoloop | skill plus CLI runtime | skill plus CLI runtime | CLI runtime |
| Handoff/pickup | hook plus CLI runtime | CLI runtime | CLI runtime |
| PR watch | daemon plus hook target | daemon plus CLI target | daemon plus manual flush |
| Release checks | CLI | CLI | CLI |
| Plugin/dist | `.claude-plugin` package | `.codex-plugin` package | `.cursor/rules` package |

## Contract

Host differences are allowed only at the UI or enforcement layer. They must not change the workflow contract:

- non-trivial work needs an atomic plan
- execution needs fresh evidence
- handoff/pickup is explicit and local-first
- PR watch state is persisted under `.bdc/`
- release checks scan source, dist, archive, and history
- unsafe external state changes require explicit approval
- private data stays out of public artifacts

## Claude Code

Claude Code is the richest adapter target because it can use:

- slash commands
- native skills
- specialist agents
- session and tool hooks
- startup resume hints
- prompt-time PR event flush

BDC installs project-local assets and can also build a Claude plugin dist. When hooks are unavailable or not installed, the shared CLI gates remain the fallback.

## Codex

Codex uses:

- `AGENTS.md` projection
- skills projection
- specialist agent prompt files
- shared CLI gates
- project-local `.bdc/` runtime state

Codex may not expose every Claude-native hook shape. BDC therefore treats the CLI runtime as the authority for evidence, plans, handoffs, release checks, and PR watch state.

## Cursor

Cursor is rules-first mode:

- `.cursor/rules/bdc.mdc` carries the behavior kernel
- the shared CLI performs checks
- native hook and skill surfaces are treated as degraded unless the user adds their own integration

Cursor can still run BDC workflows, but more actions are explicit CLI calls instead of native UI events.

## Degradation Rule

`bdc doctor` must report degraded features clearly. Degraded does not mean broken; it means the host lacks a native surface and BDC uses a CLI fallback.

If a host cannot enforce a safety gate natively, the adapter must point to the CLI command that enforces it.

## Verification

Compatibility changes should run:

```bash
bdc projection-hygiene .
bash tests/dist-build.sh
bash tests/install.sh
```
