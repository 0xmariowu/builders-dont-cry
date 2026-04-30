# Git Branch and Worktree Lifecycle

This standard defines advisory Git branch and worktree behavior for local Claude Code work. Project-level rules can override naming, but not safety checks.

## Branch naming

Use short, lower-case branch names with a clear intent prefix:

| Prefix | Use for |
|---|---|
| `feature/<topic>` | New behavior or user-visible capability. |
| `fix/<topic>` | Bug fixes and regression repairs. |
| `chore/<topic>` | BDC, tooling, dependency, or maintenance work. |
| `docs/<topic>` | Documentation-only changes. |
| `spike/<topic>` | Disposable investigation where merge is not expected. |

Prefer topic names that match the active plan slug or issue slug. Keep names stable across sessions so handoff and recovery remain searchable.

## Worktree creation

Create a worktree when work needs isolation from the current checkout, such as parallel implementation, risky refactor, review reproduction, or a clean experiment.

Use one worktree per branch. Do not share one branch across multiple active worktrees. Instead, create a separate branch or finish the current branch first. Because: shared branch state makes dirty files and commits ambiguous.

Do not let agents place worktrees inside the normal projects directory. Instead, use the configured isolation location. Because: sibling worktrees beside real projects look like permanent projects and are easy to delete incorrectly.

Worktree helpers are create-only. They may create or enter an isolated worktree, then wait for instructions. They must not remove worktrees.

## Deletion rules

Delete a worktree only when all checks are true:

| Check | Required evidence |
|---|---|
| Clean files | `git -C <worktree> status --porcelain` returns empty. |
| No unpushed commits | `git -C <worktree> log @{u}..HEAD` is empty when an upstream exists, or the branch is intentionally local and no longer needed. |
| Merged or disposable | The branch is merged, superseded, or explicitly marked as a spike/disposable branch. |
| No active handoff | No active plan, handoff, or session note points to this worktree as the next action. |

Do not remove a dirty or unpushed worktree with `--force` during normal cleanup. Instead, save a patch or handoff, show the exact path and branch, and wait for explicit confirmation. Because: force removal can destroy the only copy of active work.

## Stale Cleanup

For stale worktrees, prefer this order:

1. Inspect: `git worktree list --porcelain`
2. Verify clean status and unpushed commits for each candidate.
3. Remove safe stale worktrees with `git worktree remove <path>`.
4. Delete merged branches with `git branch -d <branch>`.
5. Prune metadata with `git worktree prune`.

Do not use `git branch -D`, `git worktree remove --force`, or `rm -rf <worktree>` unless the user explicitly confirms after seeing the affected path, branch, dirty status, and unpushed status. Because: forced cleanup is irreversible in the common failure case.

## Main Branch Safety

Do not push directly to `main` or `master` for feature, fix, refactor, migration, or deploy work. Instead, use the branch and review flow for that repository. Exception: local-only BDC edits with no remote PR flow may remain unpushed if the active plan says local-only. Because: direct pushes bypass review and make rollback harder.
