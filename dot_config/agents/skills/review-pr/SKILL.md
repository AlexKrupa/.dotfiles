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

This skill adds PR context to `review-diff`, with the same read-only constraints. Output: one
Markdown review file at `~/.ai/<repo>/reviews/<date>-pr-<number>-<branch>-<author>.md`.

An empty argument means "the PR of the current branch". Outside the PR's repo, only a URL works.

## REQUIRED SUB-SKILL

Use `review-diff` for the audit and the review file. Give it `target_ref` as the parent override
(see "Parent override" in `review-diff`). `target_ref` is the fresh `<remote>/<target>`
remote-tracking ref. Do not use the local target branch, because it can be out of date. Do not
repeat what `review-diff` does: git discovery and grading. After it writes the review file, add the
PR context to that file (see "Review file").

## PR data

The forge skill of the PR's host gets all PR data: `gitlab` for GitLab. The host is the host of the
URL, or else the host of the remote of the current repo. If no forge skill matches the host, stop
with one line. Ask the forge skill for this data:

- PR: number, URL, title, description, state, draft flag, labels, author, CI status, source branch,
  target branch, and project.
- `clone`: the local clone of the project.
- The update of the branches in `clone`: the local source branch moves to the PR tip with no
  checkout. The output is `remote` and `target_ref`, the fresh remote-tracking ref of the target
  branch.
- The threads of the PR, with no system notes: authors, resolvable, resolved, note count, first body
  (short), and files.
- Optional: a check that the files of the local diff are the files of the PR.

## Workflow

1. Get the PR and `clone` from the forge skill (see "PR data"). If it stops, show its line and stop.
2. Run `git -C <clone> branch --show-current`. If the output is not the source branch, stop. Tell
   the user the current branch and the PR branch, and give the options. For example: switch to the
   PR branch. If the working tree is dirty, stash the changes first. Do none of them before the user
   selects it.
3. Get the update of the branches from the forge skill: `remote` and `target_ref` (for example
   `origin/main`). Get `reviewed_head` with `git rev-parse HEAD`. If the session working directory
   is not `clone`, start each later Bash command with `cd <clone> &&`. Also give file tools absolute
   paths below `clone`. If the PR author is not the user of the session, and no line of
   `kamaji config get bots.authors` is in the author name, run `kamaji role theirs` in `clone`. The
   daemon starts the watch of the PR from this role.
4. Get the review file path with the `pr-<number>` prefix (see "Review file"). Use `review-diff`
   with `target_ref` as the parent override, and tell it to write the review file to that path. Do
   not rename the file after. Read the review file before you add to it.
5. Get the threads from the forge skill. Select the threads for the review file (see "Discussion
   filtering").
6. Optional: get the file check from the forge skill. If the files are different, write the
   difference in Context.
7. Add the PR context to the review file (see "Review file").
8. Reply as `review-diff` "Final reply" tells. Put one line before the review verdict:
   `Change: <what the PR changes and why, in 1-2 sentences>`. Use the description and the diff. Do
   not copy the description.

## Discussion filtering

The threads have no system notes. If one of these is true, put a thread in the review file. Else,
leave it out.

- The note count is 2 or more.
- The thread is resolvable and not resolved.
- One of its files is in an audit finding.

A bot thread has the SAST, coverage, or CI bot in its authors. If its first body has the name of a
specific file or function, or a real failure message, put it in the review file. Else, leave it out.
Do not include status messages. Write one line for each thread. Do not copy full bodies.

## Review file

Path: `~/.ai/<repo>/reviews/<date>-pr-<number>-<branch>-<author>.md`. Get it from the
`review-report-path.sh` helper with `pr-<number>` as the prefix. Do not make the slug yourself:

```sh
path="$(~/.config/agents/bin/review-report-path.sh "<target_ref>" "pr-<number>")"
```

`<author>` is the **majority git commit author** from the helper, not the user name on the forge.
The helper makes the repo, author, and branch slugs and removes diacritics. If the file exists,
overwrite it.

`~/.config/agents/references/review-file.md` has the format and the order of the sections. Add to
the base review file:

1. **Context**:
   - Write the PR description in one paragraph. If it is empty, write "no description provided".
   - Coverage check: compare the description with the changes in the diff. Write what the
     description does not tell.
2. **Discussions**:
   - One bullet for each selected thread: the reviewer, the main point, and the resolution state. If
     the thread is not resolved or does not agree with the audit, add your opinion.
   - One bullet for each selected bot finding.
   - If a thread or a bot finding matches a finding, give the id of the finding, and do not describe
     the problem again. Do not change the finding.
3. **Metadata**, before the `Scope` line: `PR` (the URL), `Target`, `Labels`, `State` (with the
   draft flag), and `CI`.

## Review watch

The watch rules for the PR after the review (`review.md` of kamaji) take four items from this
skill:

- The PR head of the review: `reviewed_head` from workflow step 3.
- The severity of a finding: `review-diff`, section "Severity".
- The format of the review file for a next round: `~/.config/agents/references/review-file.md`,
  section "Next round".
- The comparison of two versions of the PR, after a push:

  ```sh
  ~/.config/agents/bin/git-interdiff.sh <old_base> <old_head> <new_base> <new_head>
  ```

  The output is the content change. The changes of the target branch are not in it.
  - Exit `1` with `unknown commit`: the old version is not in the local repo.
  - Empty output: the content did not change.

## Hard constraints

All constraints of `review-diff`, and also:

- No writes to the forge: no approve or revoke, comment, update, merge, close, or other write, with
  a CLI or the API.
- No `git push`, commits, amends, or rebases.
- Branch changes occur only through the update of the branches by the forge skill (fast-forward
  only), or after the user selects an option in workflow step 2.

## Red flags - stop and think again

- You are about to use `review-diff` without the PR's `target_ref` as the parent override. The
  default parent detection selects the nearest local ancestor branch. For stacked PRs, the findings
  are then wrong.
- You are about to write to the forge: approve, comment, update, or merge. This skill is read-only.
- You copy full discussion text into the review file. Write a summary.
- You review while the PR branch is not checked out, because "the diff is sufficient". `review-diff`
  needs the working tree to examine the files, not only the diff hunks.
- You are about to run `git switch`, `git checkout`, or `git stash` before the user selects that
  option.
- After a push, you are about to use `review-diff` for the full PR. Review only the output of
  `git-interdiff.sh`.
- After a force push, you are about to use the update of the branches by the forge skill. It stops
  on divergence. Use `git fetch`.
