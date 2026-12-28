---
name: review-pr
description: >-
  Review of a pull request. Input: a URL, an id, a branch, or the current branch. Works on each
  forge that has a forge skill: GitLab now. Adds PR context (description, discussions, labels, bot
  findings) to the branch audit. Read-only.
argument-hint: "[pr-url | pr-id | branch] (none: current branch)"
disable-model-invocation: true
allowed-tools:
  - Bash(~/.config/agents/bin/review-report-path.sh *)
  - Bash(~/.config/agents/bin/git-interdiff.sh *)
  - Bash(kamaji *)
---

# review-pr

This skill adds PR context to a `review-diff` audit, with the same read-only constraints. Output:
one Markdown review file at `~/.ai/<repo>/reviews/<date>-pr-<number>-<branch>-<author>.md`.

Without an argument, it reviews the PR of the current branch. Outside the PR's repo, only a URL
works.

## REQUIRED SUB-SKILL

Use `review-diff` for the audit and the review file. Pass it `target_ref` as the parent override
(see "Parent override" in `review-diff`). `target_ref` is the freshly fetched `<remote>/<target>`
remote-tracking ref. Do not use the local target branch, because it can be out of date. Leave git
discovery and grading to `review-diff`. After it writes the review file, add the PR context to that
file (see "Review file").

## PR data

Get all PR data through the forge skill for the PR's host, for example `gitlab` for GitLab. Take the
host from the URL, or from the remote of the current repo if there is no URL. If there is no forge
skill for that host, say so in one line and stop. Get this data:

- PR: number, URL, title, description, state, draft flag, labels, author, CI status, source branch,
  target branch, and project.
- `clone`: the local clone of the project.
- The branch update in `clone`: it moves the local source branch to the PR tip without checking it
  out. It returns `remote` and `target_ref`, the freshly fetched remote-tracking ref of the target
  branch.
- The PR's threads, without system notes: authors, resolvable, resolved, note count, first body
  (short), and files.
- Optional: a check that the local diff has the same files as the PR.

## Workflow

1. Get the PR and `clone` from the forge skill (see "PR data"). If it stops, show its message and
   stop.
2. Run `git -C <clone> branch --show-current`. If it is not the source branch, stop. Tell the user
   the current branch and the PR branch, and offer options, for example switching to the PR branch,
   stashing first if the working tree is dirty. Do nothing until the user picks one.
3. Run the branch update of the forge skill: `remote` and `target_ref` (for example `origin/main`).
   Get `reviewed_head` with `git rev-parse HEAD`. If the session working directory is not `clone`,
   start every later Bash command with `cd <clone> &&`, and pass absolute paths inside `clone` to
   file tools. If the PR author is not the user of the session, and no line of
   `kamaji config get bots.authors` is in the author name, run `kamaji role theirs` in `clone`. The
   daemon starts watching the PR based on this role.
4. Get the review file path with the `pr-<number>` prefix (see "Review file"). Use `review-diff`
   with `target_ref` as the parent override, and tell it to write the review file to that path. Do
   not rename the file afterwards. Read it before you add to it.
5. Get the threads from the forge skill, and select the ones to include in the review file (see
   "Discussion filtering").
6. Optional: run the file check of the forge skill. If the files differ, describe the difference in
   Context.
7. Add the PR context to the review file (see "Review file").
8. Reply as described in "Final reply" in `review-diff`. Add one line before the verdict:
   `Change: <what the PR changes and why, in 1-2 sentences>`. Use the description and the diff. Do
   not copy the description.

## Discussion filtering

Include a thread in the review file only if at least one of these is true:

- The note count is 2 or more.
- The thread is resolvable and not resolved.
- One of its files is in an audit finding.

A bot thread is one whose authors include the SAST, coverage, or CI bot. Include it only if its
first comment mentions a specific file or function, or contains a real failure message. Leave out
status messages. Write one line per thread, and do not copy full comments.

## Review file

Path: `~/.ai/<repo>/reviews/<date>-pr-<number>-<branch>-<author>.md`. Get it from the
`review-report-path.sh` helper with `pr-<number>` as the prefix. Do not build the slug yourself:

```sh
path="$(~/.config/agents/bin/review-report-path.sh "<target_ref>" "pr-<number>")"
```

`<author>` is the **majority git commit author** from the helper, not the user name on the forge.
The helper builds the repo, author, and branch slugs and removes diacritics. If the file exists,
overwrite it.

The format and order of the sections are in `~/.config/agents/references/review-file.md`. Add these
to the file that `review-diff` wrote:

1. **Context**:
   - Summarize the PR description in one paragraph. If it is empty, write "no description provided".
   - Coverage check: compare the description with the changes in the diff. List what the description
     leaves out.
2. **Discussions**:
   - One bullet for each selected thread: the reviewer, the main point, and the resolution state. If
     the thread is unresolved or disagrees with the audit, add your assessment.
   - One bullet for each selected bot finding.
   - If a thread or bot finding matches one of the audit findings, refer to it by id instead of
     describing the problem again. Do not change the finding.
3. **Metadata**, before the `Scope` line: `PR` (the URL), `Target`, `Labels`, `State` (with the
   draft flag), and `CI`.

## Review watch

The watch rules for the PR after the review (`review.md` of kamaji) use four things from this skill:

- The PR head of the review: `reviewed_head` from workflow step 3.
- How to grade a finding: `review-diff`, section "Severity".
- The format of the review file for later rounds: `~/.config/agents/references/review-file.md`,
  section "Next round".
- The comparison of two versions of the PR, after a push:

  ```sh
  ~/.config/agents/bin/git-interdiff.sh <old_base> <old_head> <new_base> <new_head>
  ```

  It prints what changed in the PR itself, without changes that came from the target branch.
  - Exit `1` with `unknown commit` means that the old version is not in the local repo.
  - Empty output means that the content did not change.

## Hard constraints

All the constraints of `review-diff` apply, plus these:

- Do not write to the forge, whether with a CLI or the API: do not approve, revoke, comment, update,
  merge, close, or change anything else.
- No `git push`, commits, amends, or rebases.
- Change branches only through the forge skill's branch update (fast-forward only), or after the
  user picks an option in workflow step 2.

## Red flags - stop and think again

- You are about to use `review-diff` without the PR's `target_ref` as the parent override. By
  default, it picks the nearest local ancestor branch as the parent, which gives wrong findings for
  stacked PRs.
- You are about to write to the forge: approve, comment, update, or merge. This skill is read-only.
- You copy full discussion text into the review file. Write a summary.
- You review without checking out the PR branch, because "the diff is enough". `review-diff` needs
  the working tree to read whole files, not only the diff hunks.
- You are about to run `git switch`, `git checkout`, or `git stash` before the user has picked that
  option.
- After a push, you are about to use `review-diff` for the full PR. Review only the output of
  `git-interdiff.sh`.
- After a force push, you are about to use the forge skill's branch update. It stops if the branches
  have diverged. Use `git fetch` instead.
