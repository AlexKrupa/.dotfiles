---
name: develop
description: >-
  The implement phase of the workflow. Implements a chain of plan tasks or a spec. Use when the
  workflow or the user calls it.
argument-hint: "<plan or spec path> [tasks]"
disable-model-invocation: true
---

# develop

Implements a plan or a spec. You decide how to work. This skill tells only what the result needs.

Read the plan and its spec first. In a plan, do the tasks that the main session gives you and that
are not `done`. With no task list, do all tasks that are not `done`. Do all the work with no stop.
If you cannot continue without the user, or if the next action is hard to undo or outward-facing,
stop and report.

## Result

- Each change of behavior has a test, if the project can test it. Write the test of a behavior
  before its code. For a bug fix, see the regression test fail before the fix.
- Use the test levels of the plan or the spec. With no level given, test through a public API.
  You can also test an internal unit with complex logic directly, for example an algorithm. Do not
  make private code public only for a test.
- If the repo has `GLOSSARY.md`, add the terms of the spec's `## Terms` section that are new to it,
  in the task that first uses them.
- Each task is one or more atomic commits. If the project saves changes in a different way, use
  that way.
- After a task, set its `**Status:**` line to `done`.
- If you do something different from the plan or the spec, continue, and add a line to a
  `## Deviations` section at the end of that file: what is different, and why. Small choices that
  the file leaves open are not deviations.

## Checks

- Run the smallest check that can find the likely failure of the change. A text change can need
  none.
- Run the tests after a group of edits, not after each edit. If a build or test run is slow, use
  one run for several tasks.
- Do not run a check again if nothing changed that can affect its result.
- Run broad checks at the end only if the change is heavy or touches shared code. Say why. Else, CI
  does it.
- Do not review each task, and do not start reviewers. The review phase comes later.
- Report only results that you saw.

## End

Compare the result with each spec scenario that your tasks cover: the `**Covers:**` lines of a
plan, or all scenarios of a spec with no plan. Fix a difference, or record it in `## Deviations`.
Make sure that your tasks are `done` and that the working tree is clean. Do not open a PR. End with
a report to the main session: the commits, the check results, the deviations, and the tests of
internal units that the plan and the spec do not name.

Outside a git repo, report the changed files in place of the commits. Do not run `chezmoi re-add`:
the main session runs it before the review.
