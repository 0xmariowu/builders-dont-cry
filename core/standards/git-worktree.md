# Git Branch And Worktree Lifecycle

This standard defines advisory branch and worktree behavior for agent work. Project-level rules can override naming, but not safety checks.

## Branch Naming

Use short, lower-case branch names with clear intent:

| Prefix | Use for |
|---|---|
| `feature/<topic>` | New behavior or user-visible capability |
| `fix/<topic>` | Bug fixes and regressions |
| `chore/<topic>` | Tooling, dependencies, harness, or maintenance |
| `docs/<topic>` | Documentation-only changes |
| `spike/<topic>` | Disposable investigation |

## Worktree Creation

Create a worktree when work needs isolation from the current checkout, such as parallel implementation, risky refactor, review reproduction, or clean experiments.

Do not share one branch across multiple active worktrees. Instead create a separate branch or finish the current branch first. Because: shared branch state makes dirty files and commits ambiguous.

## Deletion Rules

Delete a worktree only when all checks are true:

| Check | Evidence |
|---|---|
| Clean files | `git -C <worktree> status --porcelain` is empty |
| No unpushed commits | `git -C <worktree> log @{u}..HEAD` is empty when upstream exists |
| Merged or disposable | Branch is merged, superseded, or explicitly a spike |
| No active handoff | No plan, handoff, or session note points to it |

Do not remove a dirty or unpushed worktree with force during normal cleanup. Instead show path, branch, dirty status, and unpushed status, then wait for explicit confirmation.

## Main Branch Safety

Do not push directly to `main` or `master` for feature, fix, refactor, migration, or deploy work. Instead use branch plus PR. Because: direct pushes bypass review and make rollback harder.
