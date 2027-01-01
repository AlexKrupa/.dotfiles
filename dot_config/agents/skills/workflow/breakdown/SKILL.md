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
task says what must be true at the end. The developer decides how to get there.

Save the plan to `<artifacts>/plans/YYYY-MM-DD-<optional-ticket-id>-<feature-name>.md`.
`~/.config/agents/workflow/workflow.md` explains how to get `<artifacts>`. Make sure every
requirement in the spec is covered by a task. Do not ask the user to review the plan. End with "Plan
complete and saved to `<path>`".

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

Keep the `### Task <N>:` heading and the `**Status:**` line exactly as shown, because scripts count
them.

## Tasks

- A task is a vertical slice: its result can be checked on its own, and the project still works
  after it. Setup, tests, and docs are part of the task that needs them.
- Make a task as large as one agent can handle with the code in its context. Fewer, larger tasks are
  better than many small ones.
- Do not write steps, code, commands, or lists of test cases. Refer to the spec instead of copying
  it.
- If several tasks need the same new code, it is its own task, and the others are blocked by it.
- A `## Target` in the spec is its own task. It is done when the check passes. If the check needs a
  new script, that is an earlier task.
- List only real dependencies in `Blocked by`. Tasks that do not block each other can run in
  parallel.
- A mechanical change across the whole code base has three parts: add the new form, move the callers
  in groups, remove the old form.

## Stacks

If the user agreed to a stack, add a `## Branches` section before the first task, with one line for
each branch, bottom first: `- <branch name>: tasks <first>-<last>`.
