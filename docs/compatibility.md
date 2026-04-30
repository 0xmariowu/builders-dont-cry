# Compatibility

BDC has one core contract and host-specific projections.

| Capability | Claude Code | Codex | Cursor |
|---|---|---|---|
| Skills | native/package | plugin skills | rules-first |
| Commands | `.claude/commands` dist | CLI projection | CLI/manual |
| Hooks | native target | runtime-dependent | CLI/manual |
| Agents | native specialist agents | projected prompts/agents | CLI-assisted |
| Progress dashboard | native task/todo target | CLI snapshot | CLI snapshot |
| Autoloop | skill + CLI runtime | skill + CLI runtime | CLI runtime |
| PR watch | daemon + hook target | daemon + CLI target | daemon + manual flush |
| Release checks | CLI | CLI | CLI |
| Plugin/dist | `.claude-plugin` package | `.codex-plugin` package | `.cursor/rules` package |

## Support Levels

Claude Code is a full adapter target.

Codex is a full adapter target where Codex supports plugin skills and project rules. BDC provides projected skills, agent prompts, and CLI gates.

Cursor is rules-first mode. Cursor does not have the same native skill/hook surface, so BDC uses rules plus the shared CLI runtime.

`bdc doctor` must report degraded features clearly.
