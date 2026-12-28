---
name: review-me
description:
  Self-review of the current branch, or of a chezmoi dotfiles change. Applies the fixes in code
  that the branch added and folds them into branch commits. Asks before changes to code that
  existed before the branch, and before large drift from the spec. If the spec or plan asks for a
  clear bug, fixes it without asking.
argument-hint: "[plan or spec path] [open findings path] [stack [<bottom branch>]]"
disable-model-invocation: true
allowed-tools:
  - Bash(~/.config/agents/bin/git-squash-fixups.sh *)
  - Bash(~/.config/agents/bin/git-absorb-fixes.sh *)
  - Bash(~/.config/agents/bin/git-stack-ranges.sh *)
---

# review-me

`review-diff` does the audit and writes the review file. This skill decides what to do with the
findings and adds a fix loop. It uses `git absorb` to turn each fix into a fixup for the commit it
belongs to. It never pushes. It rewrites history only through `git-squash-fixups.sh`, without
asking, and reports each squash.

## Auto mode

Auto mode is on when the caller asks for it, as the workflow's review subagent does. If the user
runs `/review-me` directly, that is standalone mode.

In auto mode, do not show the prompt from loop step 4. Leave the ask-first items open in the review
file and list them in the final reply, so that the caller can ask the user.

## Stack mode

Stack mode reviews a whole git-spice stack in one audit, and moves each fix into the branch that
added the code. It is on when the caller asks for it, or when the skill arguments have `stack`.
Otherwise, the scope is one branch, even if that branch is part of a stack.

- Step 0 also runs `~/.config/agents/bin/git-stack-ranges.sh`. If the caller specified a bottom
  branch, pass it as the argument. The stack then starts at that branch, and the branches below it
  are not reviewed. If the script exits `1`, stop and show its message.
- In all steps, `<parent>` is the value of the script's `parent:` line.
- In step 1, pass this parent to `review-diff` as the parent override, and the script's output as
  the stack ranges.
- In step 6, commit each `needs-message` file. Note the new SHA and the last commit of the branch
  that the finding belongs to (the `Branch` column).
- In step 7, pass `parent <parent>` to `deslop`.
- In step 10, add `<new SHA>:<last commit of the branch>` for each commit you noted in step 6,
  except those on the top branch.

## Dotfiles mode

Dotfiles mode is on if chezmoi manages the changed files, meaning that `chezmoi source-path <path>`
succeeds. There is no branch or history to squash fixes into, because chezmoi commits each
`chezmoi re-add` and pushes it to the trunk. The other sections apply, with these changes:

- The change to review is the SHA or range in the skill arguments. If there is none, it is the last
  commit in the source repo that touched the changed source paths:
  `git -C "$(chezmoi source-path)" log -1 --format=%h -- <source paths>`. If you do not know the
  paths, ask the user.
- Run `review-diff` in the source repo, with `--rev <change>` and source paths.
- Step 0: also run `chezmoi status <live paths>`. If the output is not empty, stop, because the
  change has edits that `chezmoi re-add` did not save.
- Edit the live files (`chezmoi target-path <source path>`), not the source files.
- Step 6: skip the absorb pass.
- Step 7: use `deslop` in file mode, with the live paths of the change.
- After step 7, run one `chezmoi re-add` with all the files that this pass changed. It makes one
  commit and pushes it. The re-review (step 8) gets the source paths of this commit.
- Step 10: skip the history pass.
- Allowed writes: the file edits and `chezmoi re-add`. No git writes.
- Final reply: add the SHA of each `chezmoi re-add` commit.

## REQUIRED SUB-SKILLS

- `review-diff` - does the audit and writes the review file. Leave the git discovery, checklist,
  severities, and review file to it. Read the review file before you continue, and edit it only in
  loop steps 2 and 4.
- `deslop` - the required writing pass on prose, comments, and commit messages (loop step 7). Do not
  edit wording or messages yourself. Do not skip it because the diff "has no docs".

## Spec and plan

If you pass `review-diff` the spec path, it checks the branch against the spec. To find the paths:

- Auto mode: the caller passes the plan path.
- Standalone mode: the path in the skill arguments. If there is no argument and the conversation has
  a plan path, use that path.
- The `**Spec:**` line of a plan has the spec path. You can also use a spec without a plan.

Pass the spec and plan paths to `review-diff` in step 1 and in each re-review pass (step 8). Without
them, `review-diff` skips the drift check.

A caller can also pass an open findings file, with findings and decisions that an earlier step
deferred or left open. In standalone mode, it is the second path in the skill arguments. Pass it to
`review-diff` in step 1 only. The re-review passes keep the findings that came from it.

## Fix policy

The severities are the `review-diff` severities: `critical`, `high`, `medium`, `low`.

### Apply without asking

- Findings of all severities in code that this branch added. If it is not clear how to fix
  something, move the finding to the ask group. The re-review pass (step 8) checks the fixes.
- Typos in string literals. Comments and docs are for `deslop` (step 7).
- Lint and format problems. Use the repo's configured tool, for example `eslint --fix`,
  `ruff format`, `gofmt`, or `cargo fmt`. Look for the tool instead of editing by hand.

You can make these fixes even if they drift slightly from the plan.

If a fix contradicts the spec or the plan, apply it without asking only if it is obviously and
objectively better. An example is a spec that asks for behavior that turns out to be a clear bug:
correct behavior always takes priority over a mistake in the spec or the plan. If a reviewer could
reasonably defend the spec or the plan, ask first.

### Ask first - one grouped prompt

- Large drift from the spec, and fixes that contradict the spec or the plan and are not obviously
  better. Either the spec or the code could be wrong, and only the user knows which.
- A change to code that this branch did not add (out-of-scope cleanup), including every existing
  problem in the review file.

### Allowed git writes

Do not use any other git writes.

- The git writes of the `git-fixup` skill: the absorb pass (step 6) and the history pass (step 10).
- The git writes of the `deslop` pass (step 7), which include the `amend!` commits from
  `git-reword-fixup.sh`.

In stack mode, `<parent>..HEAD` is the range of the whole stack.

Also allowed: read and stage commands (`git add`, `git status`, `git diff`, `git blame`, `git log`).

Forbidden: `git push`, PR and issue operations, and edits to files outside the branch diff.

## Commit history

This applies only to a self-review. `review-diff` does not check the history, because it also
reviews other people's branches, and their history is not yours to change.

The history pass (step 10) always runs the squash from the `git-fixup` skill, even if there are no
repair commits. Pass it one squash for each repair commit you find with the rules in
`~/.config/agents/references/commit-history.md`. Do not ask first, in either mode, because the user
can undo the rewrite with the backup ref. For the final reply, write the squash lines described in
`git-fixup`.

## Loop

0. **Precondition:** run `git status --porcelain`. If the output is not empty, stop. Show the
   changed paths and tell the user to stash or commit, then try again. Do not stash. The user's
   changes must stay separate from the ones this skill makes.
1. Use `review-diff` with the spec and plan paths and the open findings path (see "Spec and plan").
   In stack mode, also give it the parent override and the stack ranges. Read the review file.
2. Sort the open findings and the existing problems into two groups: apply without asking, and ask
   first. Leave out existing problems that are fixed or that the user declined in an earlier pass.
   Add a `**Decide:**` line to every ask-first finding that does not have one. A `low` finding with
   this line needs a full block.
3. Apply the fixes that do not need a question, file by file. If the files are independent, edit
   them in parallel.
4. For the ask-first findings, show **one** grouped prompt:
   - For each finding: the id, title, severity, files, and the proposed change in at most 3 lines.
   - The user selects apply or skip for each id.
   - Apply the items that the user approves.

   After steps 3 and 4, update the review file as described in
   `~/.config/agents/references/review-file.md`: the status and the block of each fixed or declined
   finding, the status of each fixed existing problem, the verdict, and the counts. A declined
   finding of any severity gets `💤 skipped` and the reason. Leave a declined existing problem as it
   is.

5. If you can find the repo's validation, run it for the affected code only: tests, type check,
   lint. Look in the `package.json` scripts, `Makefile`, `justfile`, `pyproject.toml`, `Cargo.toml`,
   and similar files. If you find no validation, tell the user. Do not make up commands.
6. **Absorb pass.** Do this only if you applied at least one fix in this pass, and the validation
   passed or there is none. Fold the fixes into the branch commits with the `git-fixup` skill, and
   commit its `needs-message` files.

   - `<parent>`: the `parent:` value from the `review-diff` context. Do not calculate it again.
   - The files: only those that this skill changed in this pass.
   - In stack mode, note the SHA of each new `needs-message` commit for step 10 (see "Stack mode").

7. **Writing pass (REQUIRED).** Only in the first pass, when the working tree is clean again: use
   `deslop` in branch mode (no arguments, or `parent <parent>` in stack mode). It reads the writing
   rules, fixes prose and commit messages, and creates its own fixup and `amend!` commits. It asks
   about deferred items in its own grouped prompt.
8. **Re-review.** If this pass did not change any files, the review file is still correct. Skip this
   step, tell the user, and go to step 10.

   Otherwise, use `review-diff` again in **re-review mode** with the spec and plan paths and three
   inputs: each file that this pass changed (the files of step 6 and the files that `deslop` changed
   in step 7), which of those files had a behavior change, and the path to the previous review file.
   It audits only that scope (see "Re-review mode" in `review-diff`), and adds a round to the same
   review file. Only pass 1 can dispatch review agents. Then go to step 2 with the updated review
   file.

9. Stop when there are no more findings you can fix without asking, or after **3 passes**. Normally,
   pass 1 makes the fixes, and pass 2 confirms them and finds follow-ups, for example a symbol that
   became unused when another one was removed. Pass 3 is a spare. If you reach the limit, the loop
   is not converging: a fix keeps reintroducing a finding, or two findings contradict each other.
   Tell the user which finding ids keep coming back.
10. **History pass (last, once).** After the loop ends and the working tree is clean, follow "Commit
    history". This comes last so that it includes the commits from steps 6 and 7. In stack mode, it
    also squashes the step 6 commits into their branches.

## Final reply

Follow the rules in `review-diff` "Final reply", with this format:

```markdown
<one-line verdict: ready to push | needs your decision on N items | validation failed>

High-impact changes:

1. `<file>:<line>` - <what changes>

Boundary changes: <the review file's Boundary changes blocks>

Structure changes: <the review file's Structure changes diagram>

Review guide:

1. `<file>` - `H2`

Needs decision:

- **H2** `<file>:<line>` - <title>

Existing problems:

- **E1** `<file>:<line>` - <the problem in at most 10 words>

Auto-fixed: <N> (<C> critical, <H> high, <M> medium, <L> low)

Check these fixes:

- **M1** `<file>:<line>` - <what changed, and why it needs your attention>

Skipped:

- **L1** `<file>:<line>` - <title>

📄 Review: `<path>`
```

Copy the Boundary changes blocks and the Structure changes diagram as they are. Omit blocks that are
not in the review file.

"Needs decision:" and its count N cover only findings. Existing problems do not affect the verdict:
if no findings need a decision, it is "ready to push". List every existing problem that is not fixed
under "Existing problems:".

The `Auto-fixed:` line counts all `✅ fixed` findings and existing problems of the review file.
Under "Check these fixes:", list every `critical` and `high` fix, and every fix that changes
user-visible behavior or contradicts the spec or the plan. If there are none, omit the block.

Add a line only in these cases:

- The validation failed: the command and the error.
- There is no validation command: say that no check verified the fixes.
- The working tree is dirty: the paths.
- `git-squash-fixups.sh` changed commits: the squash lines of `git-fixup`, the count of squashed
  `fixup!` and `amend!` commits, and the backup ref. If the restack failed, add the script error.
- The loop reached the pass limit: the ids that keep coming back.
- Stack mode: `Branches: <branch> (<N> fixes), ...`, bottom first, below the `Auto-fixed:` line.

## Red flags - stop and think again

- You auto-fix code that this branch did not add, or large drift from the spec. Ask.
- You keep a clear bug because the spec or the plan asks for it. Fix it without asking.
- You auto-fix something in a way that contradicts the spec or the plan and is not obviously better.
  Ask.
- You edit files outside `<parent>...HEAD` without asking first. Out-of-scope cleanup, including
  existing problems, needs confirmation for each item.
- You skip the re-review after making fixes. The review file is then out of date.
- You run a git write that is not in "Allowed git writes".
- You start the next pass with a dirty working tree. Stop and show the remaining changes.
- You do more than 3 passes. Stop and ask the user.
- You let `review-diff` dispatch review agents in a re-review pass. Only pass 1 may do this.
- You run the full audit in pass 2 or 3 instead of using re-review mode.
- You re-review after a pass that changed nothing, or you leave the files changed by `deslop` out of
  the scope.
- You accept a re-review file that lost a pass 1 finding just because the scoped pass did not read
  that code.
- You finish without the `deslop` pass, or you fix wording by hand.
- You rewrite history without `git-squash-fixups.sh`, or you ask before the history pass.
- You suggest squashing a commit that is useful on its own, or you suggest splitting one. Suggest
  only squashes of repair commits.
- You ask the user about an obvious squash conflict, or resolve one that is not obvious. Follow
  "Conflicts" in `git-fixup`.
- You do the history pass before the fix loop ends. The commit list is then out of date.
