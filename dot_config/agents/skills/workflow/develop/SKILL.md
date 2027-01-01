---
name: develop
description: >-
  The implement phase of the workflow. Implements a chain of plan tasks or a spec. Use when the
  workflow or the user calls it.
argument-hint: "<plan or spec path> [tasks]"
disable-model-invocation: true
---

# develop

Implements a plan or a spec. You decide how to work. This skill only says what the result must look
like.

Read the plan and its spec first. From a plan, do the tasks that the main session gave you, or all
tasks if it did not list any. Skip tasks that are already `done`. Work through them without
stopping. Stop and report only if you cannot continue without the user, or if the next action is
hard to undo or outward-facing.

## Result

- Every behavior change has a test, if the project can test it. Write the test before the code. For
  a bug fix, make sure the regression test fails before you fix the bug.
- Use the test levels from the plan or the spec. If none is given, test through a public API. You
  can also test an internal unit directly if its logic is complex, for example an algorithm. Do not
  make private code public just for a test.
- If the repo has a `GLOSSARY.md`, add any new terms from the spec's `## Terms` section to it, in
  the task that first uses them.
- Each task is one or more atomic commits. If the project saves changes in some other way, do that
  instead.
- If your work includes a `## Target`, repeat until its check passes or the limit is reached: try one
  idea, run the check, and note the idea and the result in the task, or in the spec if there is no
  plan. If the check is not a command, start a new subagent to judge it. Revert what did not help.
  Do not change the check.
- After a task, set its `**Status:**` line to `done`.
- If you deviate from the plan or the spec, continue, but add a line to a `## Deviations` section at
  the end of that file that says what is different and why. Small choices that the file leaves open
  are not deviations.

## Checks

- Run the smallest check that would catch a likely failure. A text change may not need one.
- Run the tests after a group of edits, not after each edit. If a build or test run is slow, use one
  run for several tasks.
- Do not rerun a check if nothing that affects its result has changed.
- Run broad checks at the end only if the change is heavy or touches shared code. Say why.
  Otherwise, leave them to CI.
- Do not review each task, and do not start reviewers. The review phase comes later.
- Report only results you have actually seen.

## End

Compare the result with each spec scenario that your tasks cover: the `**Covers:**` lines of a plan,
or all scenarios of a spec with no plan. Fix any difference, or record it in `## Deviations`. Make
sure your tasks are marked `done` and the working tree is clean. Do not open a PR. End with a report
to the main session: the commits, the check results, the deviations, and any tests of internal units
that the plan and the spec do not mention.

Outside a git repo, report the changed files instead of the commits. The main session saves them
before the review.
