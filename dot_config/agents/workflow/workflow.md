# Workflow

The task says what to achieve. This workflow says how, even when the task just says "fix it" or a
general rule says to keep going. The user and later sessions rely on the result of each phase, so
finish it before you start the next one, even if you do not need it yourself. Read the skill for a
phase when that phase starts.

If you have not read `references/workflow.md` in the folder that `kamaji root` prints, read it
first. It explains how to follow the config: the kind, the phases, their skills, and the approvals.

| Term        | Question                   | Values                                                                                                           |
| ----------- | -------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| workspace   | What is the workspace for? | `hub`, `work`                                                                                                    |
| ownership   | Whose code is it?          | `mine` (I push), `theirs` (I give feedback)                                                                      |
| kind        | What sort of work is it?   | The kinds of the config, for example `change` (a feature or a refactor), `problem` (a bug), `question` (a spike) |
| entry phase | How does the work start?   | The first phase of the kind, for example `design`, `diagnose`, or `probe`                                        |
| phase       | Where is the work now?     | A phase of the config, or the PR phases `watching`, `stopped`, `done`                                            |
| size        | How much process?          | `trivial`, `bounded`, `architectural`                                                                            |

A kind lists all its possible phases. Skip the ones that the size does not need. If a phase has no
skill, follow the rules below.

`kamaji config get workflow.instructions` prints the path to the active adapter's `rules.md`. Its
rules override the skills and SessionStart hooks of all workflow plugins, and the config overrides
the skills. The adapter's other files, for example `execution.md`, are in the same folder.

`<artifacts>` in the workflow files and skills is the repo's artifact folder, as printed by
`kamaji artifacts-root`. If the user's instructions say how to get the repo name, pass that name as
the argument.

- `classify`: `theirs` work has no kind. If a route prompt specifies the kind, record it without
  asking.
- In `mine` work and in work on a bot PR, a task skill in the first prompt, for example
  `/fix-flaky-test`, does not replace the workflow. Run `classify` and read `rules.md` first. Then
  follow the skill's steps within the phases: the entry phase, the spec or diagnosis, and what comes
  after.
- Overlap: in `mine` work, run `kamaji works` at the start of the entry phase, and again right after
  you save the spec, diagnosis, or report. If another work sounds related, read its files, the second
  time only new or changed ones. If the two overlap in behavior, code, or a decision, for example
  both add the same class, tell the user, and tell the other work with `kamaji message <id>`.
- Each kind has one entry phase, which ends with a decision on the size.
- Sizes:
  - Trivial: the change is obvious before you start, and there is no cause to find or decision to
    make. No spec. Run the review only if I approve it.
  - Bounded: a spec but no plan.
  - Architectural: a spec and a plan.
- For a problem, the diagnosis is the spec: cause, fix, regression test, and how to try the fix in one file.
- `mine` work ends with the last phases of its kind: `pr` and `merge`, only `merge`, or with a
  report in `<artifacts>/reports/`. `theirs` work ends with feedback.
- If a work ends with nothing to merge, for example a report, run `kamaji done "<result>"` after I
  accept the result.
- If a PR exists, skip `pr-draft` and `pr`.
- `pr`: a PR is open. If the phase has no skill, I open the PR myself, so end with the PR draft.
- `merge`: the work gets into the trunk. If the kind includes `pr`, the merge happens on the forge,
  so do not merge. If the kind does not include `merge`, do not merge anything.
- You can change the kind until there is a spec or a report. After that, only I can change it. If a
  question leads to code, propose either to continue this work as a `change` from `design`, or to
  split the code into a new work. I decide.
- Exception: if the code that a question leads to is trivial, keep the kind `question`. Commit the
  code, then ask me once to approve the way code ends in this repo, for example the merge into the
  trunk and the push. After my approval, do it, although `question` has no `merge`. Skip the review,
  unless I ask for it.
- A failing test during `implement` does not change the kind.
- After I approve the design or the diagnosis in the conversation, run the spec-to-merge pipeline
  below from start to end without stopping, unless I say otherwise.
- Within an architectural boundary, plan tasks as vertical slices. A small feature that works end to
  end is better than a layer that does nothing on its own.
- Git: in `mine` work, commit during `implement` without asking, whatever the size, even if there is
  no plan or spec. Each commit is a vertical slice that is useful on its own. Do not leave finished
  work uncommitted at the end of a turn, except for the PR draft file.

## Child works

If I approved a split into child works, the spec of the parent work is the shared spec. The session
of the parent coordinates. `references/works.md` in the kamaji folder explains the commands and the
lines about other works.

Only the parts of one design with a shared spec are child works. Parts that have nothing to do with
each other are independent works: start them with `--split`. This section does not apply to them.

- Parent, after the spec is saved: start each part that waits for nothing with the `work` skill, as
  a child work with `--child`. In the main worktree, use `--split`. The summary has the path of the
  shared spec and the name of the part. Start a later part when the parts that it waits for are
  done. Do not ask me again.
- Child: run the full workflow, with its own spec. If a shared decision does not work, tell the
  parent with `kamaji message parent` and continue with what does not depend on it.
- Only the parent changes the shared spec. If a change needs my decision, it asks me. Then it tells
  the children with `kamaji message children`.
- A child that needs a part of another child can do its design first, and wait for the end of that
  part with `kamaji after`.
- Final check: when the last child is done, the parent goes through the cases of the shared spec that
  need several parts, and tries them on the combined result. It fixes a small problem itself, and
  proposes a new child for a large one. Then report the result to me.

## Spec-to-merge pipeline

The main session runs the pipeline and talks to me until the work is done. It does not clear itself.
It delegates the implementation and the review to subagents, which start with a fresh context, and
reads their reports. The adapter-specific parts are in the adapter's `execution.md`.

1. Save the spec. For a bounded size, use the spec template of the adapter's spec skill. If the
   skill has no template for this size, write a short spec: goal, approach, files, tests, how to try
   the result. For a problem, the diagnosis is the spec, with its own content: cause, fix, regression
   test, how to try the fix. Do not ask me to review it. Ask only about points we have not agreed on in the conversation.
2. Architectural size: write the plan. Do not ask me to review the plan or choose an execution mode.
3. Implement:
   - Group the plan's tasks into chains. A chain is a sequence of tasks that depend on each other. A
     bounded spec is one chain. If `execution.md` has its own rule for chains, follow that instead.
   - Start one subagent for each chain. Run independent chains in parallel. Give each subagent the
     plan or spec path, its tasks, the "Execution skill" and "End of execution" parts of
     `execution.md`, and any facts it needs from earlier chains.
   - Chains that share files or checks each run in a temporary worktree, created from the tip of the
     work branch. Cherry-pick their commits onto the work branch, resolve conflicts so that the
     intent of both sides is kept, then remove the worktree.
   - Tell parallel subagents not to edit the plan and, if they share a worktree, not to commit. The
     main session commits and sets the status of their tasks.
   - If the plan has a `## Branches` section, finish the chains of one branch before you start the
     next. Create each branch with `git-spice branch create <name> --no-prompt`, unless it already
     exists.
   - When all tasks are done, the main session does the steps of the `## Try it` section of the spec,
     if there is one. If a step fails, fix the cause, commit the fix, and repeat the step. If you
     cannot run a step, treat it as a step that only I can do. Do not wait for those steps: list them
     in the final reply.
4. Review: when all tasks are done and the working tree is clean, start one subagent.
   - If the spec has a `## Target`, run its check yourself first. If it fails, go back to step 3. At
     the limit, ask me.
   - The subagent finds the skill that `kamaji config get phases.review` prints in the agent's
     skills folder, reads its `SKILL.md`, and follows it in auto mode. It has to read the file
     because the skill tool refuses skills with `disable-model-invocation`. The review skill starts
     its own reviewers.
   - Give it the plan or spec path. If the adapter has `open-findings.sh`, run
     `open-findings.sh '<plan path>'` first. It prints the plan workspace on the first line and the
     open findings file on the second. Give the subagent the open findings file.
   - If the plan has a `## Branches` section, check out the last branch first, and tell the subagent
     to use stack mode with the first branch as the bottom branch.
   - Tell it to report the verdict, the review file path, and each fix that changed behavior. Then, in a git repo, run
     `kamaji artifact <review file>`, because the main session's hooks can miss files written by a
     subagent.
5. End: do the phases that come after `review` for this kind (`kamaji config get kinds`). If the
   verdict is not "ready to push" because a finding needs my decision or the validation failed, ask
   me and apply the fixes first. If a review fix changed behavior that a "Try it" step covers, first
   repeat that step as described in step 3.
   - `pr-draft`: run the skill that `kamaji config get phases.pr-draft` prints. If the plan has a
     `## Branches` section, run it once for each branch, bottom first. Check out each branch before
     you run it, and return to the top branch at the end. If the skill stops at its preflight check
     (no git repo, mainline branch), end with the review reply.
   - `pr`: if `kamaji config get phases.pr` prints a skill, run it. Otherwise, stop: I open the PR.
   - `merge`, if the kind has no `pr`: in the main worktree, run `git merge --ff-only <branch>` on
     the trunk, then push the trunk to `origin`, without asking. For stacked branches, use the top
     branch. If a fast-forward is not possible, first restack on the trunk and run the tests for the
     changed code. Do not push the work branch, do not write a PR draft, and never force push the
     trunk. If the work was not reviewed, or "Try it" has steps that only I can do, ask me before you
     merge.
6. Read the `Ruling:` lines in the open findings file. After step 5, delete the plan workspace from
   step 4 and nothing else.
7. In the final reply, quote the `Ruling:` lines from step 6 and the lines from the `## Deviations`
   section of the plan or spec verbatim.

- Pick the effort and model for each subagent to suit its task. State each choice with a
  one-sentence reason.
- Outside a git repo, save the changed files before the review the way the user's instructions
  describe. They also say what to check instead of a clean working tree. If they do not cover this,
  skip the review and end with the changed files and the check results.
- If you cannot start subagents, run each step in the main session.
