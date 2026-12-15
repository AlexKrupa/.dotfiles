---
name: develop
description: >-
  The implement phase of the workflow. Implements a plan or a spec. Use when the workflow or the
  user calls it.
argument-hint: "<plan or spec path>"
disable-model-invocation: true
---

# develop

Implements a plan or a spec. You decide how to work. This skill tells only what the result needs.

Read the plan and its spec first. In a plan, continue with the tasks that are not `done`. Do all the
work with no stop. Stop only if you cannot continue without the user, or if the next action is
hard to undo or outward-facing.

## Result

- Each change of behavior has a test, if the project can test it. The order of test and code is your
  decision. For a bug fix, see the regression test fail before the fix.
- Each task is one or more atomic commits. If the project saves changes in a different way, use
  that way.
- After a task, set its `**Status:**` line to `done`.
- If you do something different from the plan or the spec, continue, and add a line to a
  `## Deviations` section at the end of that file: what is different, and why. Small choices that
  the file leaves open are not deviations.

## Checks

- Run the smallest check that can find the likely failure of the change. A text change can need
  none.
- Consider the cost. If a build or test run is slow, use one run for several edits or tasks.
- Do not run a check again if nothing changed that can affect its result.
- Run broad checks at the end only if the change is heavy or touches shared code. Say why. Else, CI
  does it.
- Do not review each task, and do not start reviewers. The review phase comes later.
- Report only results that you saw.

## Order of tasks

Work on one task after the other in this session. Use subagents only if the plan is too large for
this context, or if parallel work saves much time:

| Situation | Where a subagent works |
| --- | --- |
| One subagent at a time | this worktree |
| Parallel, with separate files, and checks that do not affect each other | this worktree |
| Parallel, with shared files or checks that affect each other, and the time saved is worth the setup | a temporary worktree for each subagent |

- Give a subagent the paths of the plan and the spec, its task number, and facts from earlier tasks
  that it needs. Tell it to follow "Result" and "Checks" of this file.
- Parallel subagents do not edit the plan. In this worktree, they also do not commit. Put this in
  their prompts, because "Result" tells them to do both. You run the shared checks, commit, and set
  the status.
- Create a temporary worktree with `git worktree add --detach <path> <work branch>` and give the
  subagent its path. Do not use `isolation: "worktree"`: it can start from trunk, without the tasks
  that are done. The subagent commits there and reports the SHAs. Cherry-pick them onto the work
  branch, resolve conflicts with the intent of both sides, then remove the worktree.
- With a `## Branches` section, finish the tasks of one branch before the next branch. Start each
  branch with `git-spice branch create <name> --no-prompt`, unless it exists.

## End

Make sure that all tasks are `done` and that the working tree is clean. Then continue with the
review handoff of the workflow. Do not open a PR.

Outside a git repo:

- For chezmoi targets, run `chezmoi re-add` with the changed paths. Then do the review handoff, with
  an empty `chezmoi status <changed paths>` in place of the clean working tree.
- Else, there is no review handoff. End with a list of the changed files and the check results.
