---
name: update-boilerplate-prs
description: Batch-process generic-boilerplate update PRs (boilerplate-update.yml / copier-update-action) across fohte org repositories. Validate, triage, resolve conflicts, and merge.
---

# Batch Processing generic-boilerplate Update PRs

Validate generic-boilerplate update PRs created by the `boilerplate-update.yml` workflow (via `fohte/copier-update-action`) and resolve conflicts via `/delegate-claude` for PRs that need intervention. MERGE-READY PRs are merged automatically once validated.

## Merge policy (read before doing anything)

- **No PR merges before `scripts/detect-content-loss` reports `OK` for it**, except under "Releasing a `LOST` hold" (Step 3). The migrated workflow runs the check before arming auto-merge; run it manually for PRs created by an older workflow version. copier leaves no conflict marker when a template update silently drops repo-specific content (e.g. v0.11.2 wiped repo-specific `CLAUDE.md` sections in 6 repos), so neither the marker check nor CI catches it. The script is mechanical: do not substitute reading the diff for running it.
- **MERGE-READY PRs are merged.** Once a PR is validated as MERGE-READY (no conflict markers + CI pass + `detect-content-loss` `OK` or a releasable `LOST` + changes correctly propagated), merge it with `gh pr merge --squash --auto` (a releasable `LOST` is merged as that section describes). No per-PR user confirmation is required.
- `scripts/auto-merge-boilerplate-prs` in Step 4 is the fast path for the version-only case: it batch-merges PRs whose diff shape is pre-validated (only `_commit` bumps), skipping the per-PR validation that Steps 5-6 perform.
- NEEDS-INTERVENTION PRs are merged only after their conflicts are resolved. When a `/delegate-claude` delegate finishes resolving conflicts, the delegate executes Step 7's "CI watch and merge protocol" (it cannot stop at scheduling `--auto` -- it must observe CI to completion and confirm `state == "MERGED"`, unless protocol step 3 stops on a hold).

## Overall Flow

1. **Understand changes**: Review what changed in generic-boilerplate itself
2. **Identify outdated repos**: Run `scripts/list-boilerplate-usage --outdated` to find targets
3. **Trigger boilerplate-update workflow runs**: Dispatch `boilerplate-update.yml` immediately instead of waiting for the weekly cron; use the workflow gate when the target has received it, and run the manual check for older workflow copies
4. **Auto-merge version-only PRs**: Run `scripts/auto-merge-boilerplate-prs` for trivial PRs left over after Step 3 (a fallback path; `boilerplate-update.yml` already auto-merges most of these itself)
5. **Validate remaining PRs**: Review diff, CI status for PRs with actual template changes
6. **Report and merge**: Merge MERGE-READY PRs; present the NEEDS-INTERVENTION list to the user
7. **Delegate template application**: Delegate via `/delegate-claude` for NEEDS-INTERVENTION PRs. Each delegate fixes conflicts, pushes, then executes the CI watch and merge protocol (Step 7) end to end until the PR reaches `state == "MERGED"` or a hold stops it

## Step 1: Understand generic-boilerplate changes

Identify the source and target versions for each PR, then review the template diff.

```bash
# Update local clone
ghq get -u fohte/generic-boilerplate

# Review changes (read versions from PRs)
cd ~/ghq/github.com/fohte/generic-boilerplate
git log v<from>..v<to> --oneline
git diff v<from>..v<to> --stat
git diff v<from>..v<to>
```

Key areas to review:

- Tool version changes in `.mise.toml`
- Dependency changes in `package.json` (watch for breaking changes)
- CI workflow changes (action versions, workflow structure)
- New file additions (e.g., `scripts/bootstrap`)
- **Distinguish template-distributed files from repo-internal files** (e.g., `.gitattributes` is repo-internal and not distributed via copier)

## Step 2: Identify outdated repositories

```bash
scripts/list-boilerplate-usage --outdated
```

The output shows each repository's current version, latest version, and whether an open update PR exists.

- `update PR: (none)` -> Step 3 will dispatch `boilerplate-update.yml` to create one
- `update PR: #<number> <url>` -> Step 3 will re-dispatch `boilerplate-update.yml`, which force-pushes the branch with the latest template state (updates the existing PR in place); run the manual content-loss check after `COMPLETED` is printed when the target has not yet received the gate

## Step 3: Trigger boilerplate-update workflow runs

Every outdated repo already has `.github/workflows/boilerplate-update.yml` (calls `fohte/copier-update-action`), which normally runs on a weekly cron and creates or refreshes the update PR itself -- including auto-merging it when `copier-update-action` reports no unresolved conflicts, lockfile sync succeeds, and the content-loss gate reports `OK`. This step dispatches that workflow immediately instead of waiting for the next scheduled run.

```bash
# Dry-run first to verify targets
scripts/trigger-boilerplate-update-prs --dry-run

# Dispatch the workflow for all outdated repos, then wait for the runs to finish
scripts/trigger-boilerplate-update-prs

# Or target specific repos, or a specific template version
scripts/trigger-boilerplate-update-prs <repo1> <repo2>
scripts/trigger-boilerplate-update-prs --target-version v0.8.12
```

The script polls every 20 seconds (up to 5 minutes), printing `DISPATCHED <repo>: boilerplate-update.yml` immediately after dispatch and `COMPLETED <repo>: conclusion=<value> (<run url>)` once each run finishes (`conclusion` is GitHub's run conclusion, e.g. `success`, `failure`, `cancelled`; any value other than `success` is treated as a failure). For repos using older workflows, a `failure` with a draft PR can indicate a content-loss hold. The updated workflow reports a confirmed `LOST` hold as `success`; `UNVERIFIED` checks and failed holds still report `failure`. The workflow adds the report to the PR body. Read the workflow log before retrying. Re-run `scripts/list-boilerplate-usage --outdated` afterward to see the resulting PRs.

### Content-loss check for PRs created by older workflow versions

The current `boilerplate-update.yml` runs this check after creating or updating a PR and before `gh pr merge --auto --squash`. A target has received the gate when its default-branch workflow contains the `Check out content-loss detector` step. Until then, its weekly cron and manual dispatch can auto-merge before the check, so run this manually immediately after dispatch and after every re-dispatch:

```bash
# Run this immediately after dispatch for a target that still uses the old workflow.
scripts/detect-content-loss
# Or target specific repos; add --dry-run to report without holding
scripts/detect-content-loss <repo1> <repo2>
```

For each open update PR, the script renders the template version the repo is currently on, and reports every removed line that the template did not own (repo-specific content) and that the PR does not add back anywhere. Template-owned lines, moves to another file, and conflict markers that keep the old side are not reported, so template-body churn does not trip it. Files the template does not render (lockfiles, etc.) and `.copier-answers.yml` are ignored. Dotted versions (3+ parts), full commit SHAs, and a trailing comma are masked when matching against the template, so a repo-specific version pin on a key the template also manages is overwritten without being reported. Logic: `scripts/find-lost-lines`.

| Result       | Meaning                                                  | Action                                                                      |
| ------------ | -------------------------------------------------------- | --------------------------------------------------------------------------- |
| `OK`         | No repo-specific line was dropped                        | Continue                                                                    |
| `LOST`       | Repo-specific lines were dropped (file and lines listed) | Held by the script. Follow "Releasing a `LOST` hold"                        |
| `UNVERIFIED` | The diff or old template render could not be obtained    | Held by the script (fail closed). Retry; stays held until a run prints `OK` |

"Held" means auto-merge is disabled and the PR is converted to draft. A held PR is released only by the delegate in Step 7 after `scripts/detect-content-loss <repo>` prints `OK` for it, or by the delegating session as described in "Releasing a `LOST` hold".

After the update PR that carries the new workflow merges, the content-loss gate runs on both the weekly cron and `workflow_dispatch` paths.

### Releasing a `LOST` hold

The script compares line by line, so a line whose value or notation changed is also reported. A line that can be restored without changing behavior or undoing a template change is restored so that the script prints `OK` (Step 7). A `LOST` that still has such a line is not releasable.

Otherwise, the delegating session (never a delegate) may release the hold and merge without asking the user, only after confirming both of the following for **every** line listed for the PR:

- The repo-specific setting or dependency the line expressed is still in effect for the same target (job, package, tool, etc.) in the PR head, and you can point to where (file and line). The same text under another target, or in a file nothing reads anymore, does not count
- The only difference is a value or notation that follows the template change (e.g. `"src/a.ts"` became `"src/a.ts!"` for a new CI check). A value the repo chose that the template's value simply replaced (e.g. `runs-on: self-hosted` became `runs-on: ubuntu-slim`) is a loss

If any line fails either condition or cannot be judged, leave the PR held, show the user the file and lines, and let them decide.

To release, once the other MERGE-READY conditions in Step 6 are met:

1. Note the head SHA (`gh pr view <number> -R fohte/<repo> --json headRefOid -q .headRefOid`) before the last run of the script, and check the lines against that commit. Each `LOST` run holds the PR again, so release after the last run
2. Run `gh pr ready <number> -R fohte/<repo>`
3. Right before merging, confirm `headRefOid` is unchanged. If it changed, start over from Step 5 and then this list
4. Merge with `a gh pr-merge <number> -R fohte/<repo>` (an agent session can run it only in vibe mode). If the merge is refused, do not substitute another command: report it to the user
5. Confirm `state == "MERGED"` as in protocol step 4 before reporting the PR as merged

## Step 4: Auto-merge version-only PRs

PRs where the only change is the `_commit` version bump in `.copier-answers.yml` can be merged automatically without manual review.

`boilerplate-update.yml` already schedules `gh pr merge --auto --squash` itself whenever `copier-update-action` reports no unresolved conflicts, lockfile sync succeeds, and `detect-content-loss` reports `OK`, so most version-only PRs from Step 3 are already auto-merging by the time you reach this step. This step is a fallback for PRs where that scheduling did not happen (e.g. the workflow run failed before reaching the merge step, lockfile sync failed and left the PR as a draft, or the PR predates this migration).

The script checks that the only diff lines are `_commit` version changes. When new template parameters are introduced (e.g., `is_web_app`), copier adds them to `.copier-answers.yml` with default values for repos that match the parameter's `when` condition. These PRs have additional diff lines beyond `_commit`, so the script automatically skips them -- they require manual validation in Step 5b.

Parameters with a `when` condition that evaluates to false for a given repo are not written to `.copier-answers.yml` at all, so those repos remain version-only and are safe to auto-merge.

```bash
# Dry-run first to verify
scripts/auto-merge-boilerplate-prs --dry-run

# Merge (enables auto-merge via --squash --auto, all repos)
scripts/auto-merge-boilerplate-prs

# Or target specific repos
scripts/auto-merge-boilerplate-prs <repo1> <repo2>
```

After this step, only PRs with actual template changes remain for manual validation.

## Step 5: Validate remaining PRs

Check the following in parallel for each PR (use subagents):

### 5a. Review the diff

```bash
gh pr diff <number> -R fohte/<repo>
```

- Check for copier conflict markers (`<<<<<<< before updating`, `=======`, `>>>>>>> after updating`)
- For each conflict, compare versions on both sides. If the `before updating` side has a newer version than the `after updating` side, flag it as a potential downgrade in the Step 6 report (the repo may have been updated independently, e.g. merged manually or via an earlier workflow run)
- Verify that Step 1 changes propagated correctly
  - Each repository's template configuration (copier-answers.yml settings) determines which changes apply. Judge "expected changes" vs "not applicable" based on the configuration
  - Ensure repository-specific customizations (non-template changes) are not broken

### 5b. Verify new template parameters match actual repo usage

When a new template parameter is introduced (e.g., `is_web_app`), copier sets it to the default value. The default may not match the repo's actual usage. Check the actual repo contents to verify.

For example, if the template adds `is_web_app: false` by default but the repo actually runs a long-running HTTP server (has a `Dockerfile`/`tsup.config.ts` from the web app scaffolding), the parameter must be corrected to `true` so the corresponding template files are generated.

Do not trust the copier-answers values blindly -- always cross-check against what the repo actually uses.

### 5c. Check CI status

```bash
gh pr view <number> -R fohte/<repo> \
  --json mergeable,mergeStateStatus,statusCheckRollup
```

If CI is failing, review logs to identify the cause.

## Step 6: Report and merge

Evaluate each PR against these criteria:

- **MERGE-READY**: No conflict markers + CI pass + `detect-content-loss` `OK` or a releasable `LOST` ("Releasing a `LOST` hold") + changes correctly propagated
- **NEEDS-INTERVENTION**: Conflict markers present, `detect-content-loss` reported `UNVERIFIED` or a `LOST` that is not releasable, or propagation issues detected

Report results in a table. For each `LOST` merged without asking the user (including one a delegate reported back), the table lists every line and the reason: where it lives now and what changed. Re-run `scripts/detect-content-loss` right before merging (the branch may have been force-pushed since Step 3), then **merge MERGE-READY PRs** with `gh pr merge --squash --auto` (for a releasable `LOST`, check the lines from this run and follow the release commands). Proceed to Step 7 only for NEEDS-INTERVENTION PRs, and only after the user confirms delegation.

## Step 7: Delegate template application

Delegate PRs that need manual intervention via the `/delegate-claude` skill. The goal is to ensure the latest template is correctly applied to each repository -- conflict resolution is just one means to that end.

### Branch name (required)

The `<branch-name>` argument for `a wm new` **must be the PR's actual branch name**, so that commits are pushed to the existing PR branch. Never create a new branch name.

```bash
gh pr view <number> -R fohte/<repo> --json headRefName -q .headRefName
```

Use the fetched value directly as the branch name. The existing remote branch will be checked out automatically.

```bash
a wm new copier-update/generic-boilerplate -R ~/ghq/github.com/fohte/<repo> --agent --label "..." --prompt "..."
```

**Do NOT invent a new branch name** like `copier-update-foo-boilerplate`. **Do NOT add `--from`** -- the branch already exists on the remote.

### Delegation prompt

Include the following in the delegation prompt:

- generic-boilerplate changes (Step 1 results)
- Issues found during validation (conflict markers, incorrect parameter values, missing files, etc.)
- Repository-specific customizations to preserve (e.g., repo-specific dependencies, local settings)
- Context for resolution decisions (e.g., lefthook-config referencing itself remotely is inappropriate)
- The `detect-content-loss` output for the PR (`LOST` files and lines), if any. Tell the delegate to handle them as in step 3 of the CI watch and merge protocol, restoring into the file that now owns the content (e.g. append to `AGENTS.md` when `CLAUDE.md` became a symlink)

### Conflict resolution rule: do NOT blindly choose `after updating` (always include in prompt)

Copier conflict markers have two sides:

- `before updating`: the repository's current state, which may have been updated independently (e.g., merged manually or via an earlier workflow run) to a newer version than the template
- `after updating`: the template's rendered result, which is NOT always the correct choice

For each conflict, compare the versions on both sides:

- If `before updating` has a newer version, keep it -- do not downgrade
- If `after updating` introduces structural changes (e.g., new `with:` inputs, format changes like SHA pinning), apply the structural change but preserve the newer version from `before updating`
- Example (version only): `before updating` has `actions/create-github-app-token@SHA-A # v3.1.0`, `after updating` has `actions/create-github-app-token@SHA-B # v3.0.0` -> keep `@SHA-A # v3.1.0`
- Example (structural + version): `before updating` has `actions/setup-node@v4`, `after updating` has `actions/setup-node@v3` with a new `with: { cache: 'pnpm' }` input -> result should be `actions/setup-node@v4` with `with: { cache: 'pnpm' }`

This rule must be explicitly included in every delegation prompt.

### copier update notes (always include in prompt)

The delegate may need to run `copier update --trust`. Always include these notes:

- `copier update` requires a clean working tree. Commit changes before running it
- `copier update` may fail with "Argument list too long" in repos with large `node_modules`. Temporarily move `node_modules` out (e.g., `mv node_modules /tmp/...`), run copier update, then restore. Commit first to avoid the dirty tree error
- If `copier update` fails mid-way, the working tree may be in a partial state. `git checkout -- .` to reset, fix the root cause, then retry
- After `copier update` succeeds, review the full diff carefully before committing. Do not commit partial/broken state

### CI watch and merge protocol (always include in prompt verbatim)

`gh pr merge --squash --auto` is a _reservation_ that fires only if CI eventually passes. Scheduling it and reporting "done" without observing CI is a violation -- if CI fails, the PR sits unmerged indefinitely and the delegator never finds out. Soft phrases like "wait for CI" are routinely ignored by child sessions, so this protocol must be copied into every delegation prompt verbatim and executed step by step:

1. **Watch every check to completion.** After pushing, run `gh pr checks <number> -R fohte/<repo> --watch --fail-fast=false` and wait until it exits. Then re-run `gh pr checks <number> -R fohte/<repo>` (without `--watch`) and read every row with your own eyes -- do not infer. Every row must be `pass` or `skipping` (path-filtered jobs and neutral conclusions are acceptable); any `pending` / `queued` / `in_progress` row means step 1 is not done yet; any `fail` row blocks merge
2. **On any failure, debug and re-push.** If any row is `fail`, run `gh run view <run-id> -R fohte/<repo> --log-failed` (find the failing run id in the `gh pr checks` output) to read the failure, fix the cause, commit, push, and return to step 1. Repeat until step 1 shows only `pass` / `skipping`
3. **Only then enable auto-merge.** Once step 1's non-watch output shows only `pass` / `skipping`, run `~/ghq/github.com/fohte/generic-boilerplate/scripts/detect-content-loss <repo>` and confirm it prints `OK` for this PR. On `LOST` / `UNVERIFIED` the script holds the PR by disabling auto-merge and converting it to draft. For `LOST`, restore every line whose setting or dependency is no longer in effect for the same target (job, package, tool, etc.) in the PR head, and every line that can be restored without changing behavior or undoing a template change, then commit, push, and return to step 1. A value the repo chose that the template's value simply replaced (e.g. `runs-on: self-hosted` became `runs-on: ubuntu-slim`) is no longer in effect: restore it, even though that undoes the template's value. If there is nothing left for you to restore and any `LOST` line remains for whatever reason, or `UNVERIFIED` persists after a retry, do not release the PR yourself: stop and report the file, the lines, and where each one lives now (if anywhere) to the delegator. With `OK`, run `gh pr ready <number> -R fohte/<repo>` unconditionally -- PRs created by `copier-update-action` with unresolved conflicts start as draft, and `gh pr merge` fails on a draft PR with `GraphQL: Pull Request is still a draft (mergePullRequest)`. `gh pr ready` on a PR that is already ready exits `0` (it just prints a notice to stderr), so no upfront `isDraft` check is needed. Then run `gh pr merge <number> -R fohte/<repo> --squash --auto`
4. **Confirm the PR is MERGED.** Run `gh pr view <number> -R fohte/<repo> --json state,mergedAt` and verify `state == "MERGED"`. If it is still `OPEN`, the merge has not happened -- wait and re-check, or investigate why auto-merge did not fire (branch protection, required reviews, mergeability). Do not report completion until `state == "MERGED"`

Reporting completion with only step 3 done (auto-merge scheduled but CI never observed and `MERGED` never confirmed) is a violation of this protocol.

### Delegation goal

The latest generic-boilerplate template (v<latest>) is correctly applied to the repository and the PR is merged. Specifically:

- All copier conflict markers are resolved
- Template parameters in `.copier-answers.yml` match the repo's actual usage (e.g., `is_web_app: true` if the repo runs a long-running HTTP server)
- All expected template-generated files are present and correct
- Repository-specific customizations are preserved: `scripts/detect-content-loss <repo>` prints `OK`, or the remaining `LOST` lines are reported as in protocol step 3
- Syntax checks pass (e.g., `jq .` for JSON, appropriate tools for TOML/YAML)
- Commit and push (no new PR needed; push to the existing PR branch)
- Execute the **CI watch and merge protocol** above end to end -- the PR must reach `state == "MERGED"` before reporting completion, unless step 3 stops on a hold

### Delegation prompt checklist

Every delegation prompt must explicitly state all of the following so the child session cannot shortcut the flow. Items marked _verbatim_ must be copied as full sections (not paraphrased) -- abbreviated or implicit versions are routinely ignored by child sessions:

1. **Conflict resolution rule** -- copy the "do NOT blindly choose `after updating`" section _verbatim_
2. **copier update notes** -- copy the "copier update notes" section _verbatim_ (clean tree, node_modules workaround, partial-state reset)
3. **CI watch and merge protocol** -- copy the "CI watch and merge protocol" section _verbatim_, including the four numbered steps and the "violation" sentence. Do not summarize as "wait for CI and merge"; the explicit `gh pr checks --watch` / `gh run view --log-failed` / `gh pr ready` / `gh pr view --json state` commands and the all-SUCCESS / `MERGED` confirmation requirements must appear in the prompt
4. **Completion report format**: PR URL, the final `state` from `gh pr view --json state` (must be `MERGED`, unless protocol step 3 stopped on a hold), a summary of conflicts resolved and CI failures fixed, and any follow-ups the user needs to be aware of
