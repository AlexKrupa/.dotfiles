---
name: breakdown
description: >-
  The plan phase of the workflow. Divides a spec into tasks. Use when the workflow or the user calls
  it.
argument-hint: "[spec path]"
disable-model-invocation: true
---

# breakdown

Divides a spec into tasks for an experienced developer who knows the spec and can read the code. A
task tells what must be true at the end. The developer decides how.

Save the plan to `<artifacts>/plans/YYYY-MM-DD-<optional-ticket-id>-<feature-name>.md`.
`workflow/workflow.md` in the folder that `watchd root` prints tells how to get `<artifacts>`. Make
sure that each requirement of the spec has a task. Do not ask for a review of the plan. End with
"Plan complete and saved to `<path>`".

## Plan

```markdown
# <Feature>

**Spec:** <spec path>

### Task 1: <result in a few words>

**Blocked by:** <task numbers, or None> **Status:** todo

<What works after this task, and why, in a few sentences.>

**Covers:** <the spec scenarios or sections of this task> **Uses:** <optional: the APIs from earlier
tasks, by name> **Gives:** <optional: the APIs for later tasks, by name> **Tests:** <the behaviors
that the tests of this task prove, and the level of each test>

**Done when:**

- <a result that a test or a command can show>

**Guidance:** <optional: a file, an existing pattern to follow, a known problem>
```

Keep the `### Task <N>:` heading and the `**Status:**` line exact: scripts count them.

## Tasks

- A task is a vertical slice: it gives a result that can be checked alone, and the project works
  after it. Setup, tests, and docs are part of the task that needs them.
- A task is as large as one agent can do with the code in its context. Fewer, larger tasks are
  better than many small ones.
- Write no steps, no code, no commands, and no list of test cases. Refer to the spec, do not copy
  it.
- `Blocked by` has only real dependencies. Tasks that do not block each other can run in parallel.
- A mechanical change across the whole code base has three parts: add the new form, move the callers
  in groups, remove the old form.

## Stacks

Only if the user agreed on a stack. Add a `## Branches` section before the first task, with one line
for each branch, bottom first: `- <branch name>: tasks <first>-<last>`.
