# Information Routing

Use this when deciding where plans, notes, handoffs, evidence, recommendations, or private observations should be written.

## Sync Levels

| Level | Meaning | Examples |
|---|---|---|
| L0 local private | Only on the builder's machine | private notes, secrets, local memory |
| L1 project-local gitignored | Inside a project but not pushed | `.bdc/`, local handoffs, local plans |
| L2 private remote | Private repository | tracked project files in a private repo |
| L3 public remote | Public repository or package | README, docs, source, CI, release artifacts |

Upgrading a level is one-way for practical purposes. Once content reaches L3, assume it can be copied forever.

## Routing Rules

- Runtime state goes to the local BDC state directory and stays gitignored.
- Handoffs go to the local BDC handoff directory unless the builder explicitly asks for a tracked artifact.
- Plans go to the local BDC plan directory or a project-approved planning path.
- Evidence goes to the local BDC evidence directory.
- Events go to the local BDC events directory.
- Private notes, local memory, lessons, and personal process observations do not belong in BDC public artifacts.
- Public docs must be sanitized, generic, and reproducible without private paths.

## Three Questions

Before writing a new file, answer:

1. Does this include secrets, private paths, internal names, or personal opinions?
   - Yes: keep it local private or project-local gitignored.
2. Does another machine or collaborator need it?
   - Yes: use the repository visibility rules.
3. Does it need to survive the current session?
   - Yes: write an AI-friendly artifact with schema, paths, status, evidence, and next action.

When unsure, choose the lower sync level.
