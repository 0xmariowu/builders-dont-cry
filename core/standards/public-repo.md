# Public Repository Rules

> Public repos (GitHub visibility = public) have stricter requirements than private repos. These rules prevent personal information leakage. Load when working on a public repo.

## Identity & PII

- Git author email must be `130952152+github-user@users.noreply.github.com`. Don't commit with `.local`, `.ts.net`, or any machine-derived email. Because: every commit permanently embeds the author email in public git history.
- Don't include personal filesystem paths (`$HOME/example/`, `$HOME/example/`), machine hostnames, or Tailscale domain names in any file. Because: these reveal personal identity and network topology.
- Don't reference private internal project codenames in public repo files. Because: these reveal private project portfolio and strategy.
- Don't put specific sensitive values (hostnames, machine names, real paths) in `.gitleaks.toml` rules. Use generic patterns only (e.g., `[a-z0-9\-]+\.ts\.net` not actual hostnames). Because: the detection config itself becomes a leak source.
- Test scripts that need external data must require the env var explicitly (`${VAR:?ERROR: Set VAR}`), not fall back to private paths (`${VAR:-${HOME}/private/...}`). Because: fallback paths leak private directory structure into public repos.

## Public Sanitize Gate

`public-sanitize-check.sh` is a narrow trigger, not a normal commit hook. It runs from `push-gate.sh` only when GitHub visibility is public, `.claude/public-repo` or `.claude/publish-upload` exists, or `CLAUDE_PUBLIC_SANITIZE=1` / `PUBLIC_UPLOAD_SANITIZE=1` is set.

Manual command:

```bash
bash ${BDC_HOME:-$HOME/.bdc}/scripts/public-sanitize-check.sh --path <repo>
```

It hard-blocks `.env`, secrets/private-key paths, private key contents, explicit `<home>` paths, and secret-looking assignments. It only warns on BDC/internal-codename references. Because: public leaks are irreversible, but private/local work should not pay a noisy global gate.

## Bootstrap & History

- Bootstrap public repos with `--visibility public` to get `.gitleaks.toml` + noreply email automatically. Because: protection must be in place from the first commit, not added later.
- Don't develop privately then "clean up and publish." Public repos should be written to public standards from the first commit. Because: cleaning up git history is error-prone and always misses something.
- Before making any repo public, run `scripts/sanitize.sh --repo <path>` and resolve all FAIL items. Because: `git rm` does not remove content from git history — only `git-filter-repo` does.
- Don't write "Removed [sensitive content]" in CHANGELOG or commit messages. Because: this tells attackers exactly what to search for in git history.
- Don't put development plans (`docs/exec-plans/`, experience notes) in public repos. Keep them in `.bdc/plans/` (gitignored) or BDC. Because: plans describe what to clean and contain the very information being cleaned.
- After renaming a product/project, run `grep -rn 'old-name' . --exclude-dir=.git` and fix until it returns 0. Then add the old name to `.gitleaks.toml` to prevent re-introduction. Because: renaming always misses locations — hooks, test fixtures, JSON comments, skill titles, HANDOFF files.

## CI / Workflows

- All GitHub Actions in workflow templates must be SHA-pinned (`@<40-char-sha> # vX.Y.Z`). Don't use floating tags (`@v4`, `@v2`, `@master`). Because: a compromised tag can inject code into every downstream project's CI. Dependabot's `github-actions` ecosystem auto-updates SHA pins.
- Workflow permissions must be declared explicitly — never rely on repo defaults. Use `contents: read` as baseline, elevate per-job only where needed. Because: implicit permissions grant more access than intended.
- Don't use `pull_request_target` in public repo workflows unless secrets or write permissions are specifically needed for forked PRs. Use `pull_request` instead. Because: `pull_request_target` runs with base branch secrets and write access — one checkout of PR head code makes it exploitable.
- Don't execute code from scanned/analyzed repos (hooks, scripts, generated files). Use static analysis instead. Because: a malicious repo achieves RCE by embedding code in files the scanner runs.
