---
name: bump
description: Use when the user asks to check, fix, or make one dependency bump.
argument-hint: "<pr-url | branch | commit | text>"
disable-model-invocation: true
allowed-tools:
  - Bash(${CLAUDE_SKILL_DIR}/bump-host.sh *)
---

# bump

Checks one dependency bump, and fixes it if CI fails. The reply gives a verdict: `safe`,
`safe after fixes`, or `needs you`.

If there are several bumps, run this skill for each, one after the other.

The helper `bump-host.sh` in the skill folder handles all calls to the forge. Run it without
arguments to see its subcommands. If it exits with code 4 (unsupported host), ask the user for the
PR description and the CI state.

## Steps

1. Find the bump. The skill arguments can be a PR URL, a branch, a commit, or free text.
   - For a URL or a branch, run `bump-host.sh pr <URL or branch>`. It prints the branches and the
     description.
   - For a commit, find its branch with `git branch -a --contains <sha>`.
   - If the input is only a dependency name, there is no bump branch. You make the bump in step 2.
2. Get the branch. If the current branch is the bump branch (for example, `/work` started this
   session on it), stay on it. Otherwise, check out the bump branch in this worktree. If there is no
   bump branch, make the bump yourself:
   - If the current branch is not a new branch for this work, make a new branch from trunk.
   - Find the latest version. If the package moved, find the new package.
   - Commit the bump. Do not push it and do not open a PR.
3. Read the diff against the target branch. Note each dependency with its old and new versions.
4. Get the release notes for each version between the old and the new version. Use the links in the
   PR description. If there are no links, search the web. List the breaking changes, deprecations,
   and behavior changes. For each one, search the repo for affected call sites. If you are checking
   the bump again after a bot push, first compare the dependency versions in the old and new diffs.
   If they are the same, write `Rebased, same versions.` and stop.
5. Look for issues reported after the release, because the release notes do not include them. Use
   the issue tracker that the project links in its README or package metadata. Examples: GitHub
   Issues (`gh search issues`), Google Issue Tracker for AndroidX, YouTrack for Kotlin.
   - Search only issues opened after the release date of the new version. Use a few targeted queries
     per dependency, with the new version and the APIs from the step 4 call sites. Do not read
     through the whole tracker.
   - Keep only behavior changes, regressions, and crashes in APIs or features that the repo uses.
     Drop feature requests, questions, and issues about other APIs.
   - If an issue is closed, keep it only if the fix is unreleased or came out in a version newer
     than the bump target.
6. Get the test result. If you made the bump in step 2, there is no CI run, so run the build and the
   tests for the affected call sites locally. Otherwise, run
   `bump-host.sh ci <URL or branch> --wait` in the background, because it can take up to 90 minutes.
   - If CI passes, do not build locally.
   - If CI fails, run `bump-host.sh failures <pipeline_id> <project_path>`. If a job failed for a
     reason unrelated to the bump (a flaky test, an infra error), do not fix it. Retry it once with
     `bump-host.sh retry <job_id> <project_path>` and wait again.
7. Fix failures caused by the bump, without asking first:
   - Commit each fix separately on the bump branch.
   - If running just the failed task or test locally is faster than CI, do that before you push.
   - If step 1 found a PR, push only after the user agrees in the conversation. Until then, list the
     fix commits under Needs you in the report.
   - If there is no PR and the bump branch is on the remote, push.
   - After a push, wait for CI again with `bump-host.sh ci <URL or branch> --wait --sha <new head>`.
8. Write the report.

## Report

- Verdict:
  - `safe`: CI or the local run passes, and no change from step 4 or issue from step 5 affects the
    repo.
  - `safe after fixes`: CI or the local run passes after your fixes.
  - `needs you`: CI still fails, the user did not want the fix, or a behavior change or an issue
    from step 5 affects a call site that no test covers.
- Dependency, old version, new version, and the release-notes links.
- Each change from step 4 that affects the repo, with its call sites as `path:line`.
- Issues after the release: title, URL, open or closed, the fix version, and the call sites as
  `path:line`.
- The fix commits.
- The CI result, with the pipeline URL.
