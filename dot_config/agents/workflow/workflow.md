# Workflow

The task says what to achieve. This workflow says how, also when the task says "fix it" or a general
rule says to continue. The result of a phase is for the user and for later sessions, so finish it
before the next phase, also if you do not need it yourself. Read the skill of each phase when the
phase starts.

If you did not read `references/workflow.md` in the folder that `kamaji root` prints, read it first.
It tells how to follow the config: the kind, the phases, their skills, and the approvals.

| Term        | Question                   | Values                                                                                                           |
| ----------- | -------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| workspace   | What is the workspace for? | `hub`, `work`                                                                                                    |
| ownership   | Whose code is it?          | `mine` (I push), `theirs` (I give feedback)                                                                      |
| kind        | What sort of work is it?   | The kinds of the config, for example `change` (a feature or a refactor), `problem` (a bug), `question` (a spike) |
| entry phase | How does the work start?   | The first phase of the kind, for example `design`, `diagnose`, or `probe`                                        |
| phase       | Where is the work now?     | A phase of the config, or the PR phases `watching`, `stopped`, `done`                                            |
| size        | How much process?          | `trivial`, `bounded`, `architectural`                                                                            |

The list of a kind has the possible phases: skip a phase that the size does not need. If a phase has
no skill, do it with the rules below.

`kamaji config get workflow.instructions` prints the path of the `rules.md` of the active adapter.
Its rules override the skills and the SessionStart hooks of all workflow plugins, and the config
overrides the skills. The other files of the adapter, for example `execution.md`, are in the same
folder.

`<artifacts>` in the workflow files and skills is the artifact folder of the repo, the output of
`kamaji artifacts-root`. If the user's instructions tell how to get the name of the repo, give that
name as the argument.

- `classify`: `theirs` work has no kind. If a route prompt gives the kind, record it with no
  question.
- In `mine` work and in work on a bot PR, a task skill in the first prompt, for example
  `/fix-flaky-test`, does not replace the workflow. Run `classify` and read `rules.md` first. The
  skill gives the steps of the task inside the phases: the entry phase, the spec or the diagnosis,
  and the steps after it.
- Each kind has one entry phase. The entry phase ends with a decision of the size.
- Sizes:
  - Trivial: the change is obvious before you start, with no cause to find and no decision to make.
    No spec. Run the review only after I approve it.
  - Bounded: a spec and no plan.
  - Architectural: a spec and a plan.
- For a problem, the diagnosis is the spec: cause, fix, and regression test in one file.
- `mine` work ends with the last phases of its kind: `pr` and `merge`, only `merge`, or a report in
  `<artifacts>/reports/`. `theirs` work ends with feedback.
- If a PR exists, skip `pr-draft` and `pr`.
- `pr`: a PR is open. With no skill, I open it: end with the PR draft.
- `merge`: the work gets into the trunk. If the list of the kind has `pr`, the merge is on the
  forge: do not merge. If the list has no `merge`, merge nothing.
- The kind can change until a spec or a report exists. After that, only I change it. If a
  question leads to code, propose to continue this work as a `change` from `design`, or to split the
  code into a new work. I decide.
- A test that fails during `implement` does not change the kind.
- After I approve the design or the diagnosis in the conversation, run the spec-to-merge pipeline
  below with no stop, unless I say otherwise.
- Plan for vertical slices for tasks within an architectural boundary. A small E2E functional
  capability is better than a non-functional layer.
- Git: in `mine` work, commit during `implement` with no question, for each size, also with no plan
  or spec. Each commit is a vertical slice that has value alone. Do not leave finished work
  uncommitted at the end of a turn. The file of the PR draft is permitted.

## Spec-to-merge pipeline

The main session runs the pipeline and talks to me during the whole work. It does not clear itself.
It gives the implementation and the review to subagents. Each subagent starts with a fresh context.
The main session reads their reports. `execution.md` of the adapter has the parts that depend on the
adapter.

1. Save the spec. For a bounded size, use the spec template of the adapter's spec skill. If the
   skill has no template for this size, the spec is short: goal, approach, files, tests. A diagnosis
   is the spec, with its own content: cause, fix, regression test. Do not ask me to review it. Ask
   only about content that the conversation did not agree on.
2. Architectural size: write the plan. Do not ask for a plan review or an execution mode.
3. Implement:
   - Group the tasks of the plan into chains. A chain is a sequence of tasks that depend on each
     other. A bounded spec is one chain. A chain rule in `execution.md` overrides this rule.
   - Start one subagent for each chain. Chains that do not depend on each other run in parallel.
     Give each subagent the plan or spec path, its tasks, the execution skill of the plan or the
     spec and the end of execution of `execution.md`, and the facts from earlier chains that it
     needs.
   - Chains that share files or checks each run in a temporary worktree, created from the tip of the
     work branch. Cherry-pick their commits onto the work branch, resolve conflicts with the intent
     of both sides, then remove the worktree.
   - Parallel subagents do not edit the plan. In the same worktree, they also do not commit. Tell
     them this. The main session commits and sets the status of their tasks.
   - With a `## Branches` section, finish the chains of one branch before the next branch. Create
     each branch with `git-spice branch create <name> --no-prompt`, unless it exists.
4. Review: when all tasks are done and the working tree is clean, start one subagent.
   - The subagent reads the `SKILL.md` of the skill that `kamaji config get phases.review` prints,
     in the agent's skills folder, and follows it in auto mode. It reads the file because a skill
     tool refuses a skill with `disable-model-invocation`. The review skill starts its own
     reviewers.
   - Give it the plan or spec path. If the adapter has `open-findings.sh`, run
     `open-findings.sh '<plan path>'` first. Its first output line is the plan workspace. The second
     line is the open findings file. Give the subagent the open findings file.
   - With a `## Branches` section, check out the last branch first. Tell the subagent to use stack
     mode, with the first branch as the bottom branch.
   - Tell it to report the verdict and the review file path. Then, in a git repo, run
     `kamaji artifact <review file>`, because the main session's hooks can miss a subagent's writes.
5. End: do the phases after `review` in the list of the kind (`kamaji config get kinds`). If the
   verdict is not "ready to push", because a finding needs my decision or the validation failed, ask
   me and apply the fixes first.
   - `pr-draft`: run the skill that `kamaji config get phases.pr-draft` prints. With a `## Branches`
     section, run it once for each branch, bottom first. Check out each branch before its run, and
     the top branch at the end. If the skill stops at its preflight (no git repo, mainline branch),
     end with the review reply.
   - `pr`: if `kamaji config get phases.pr` prints a skill, run it. Else stop: I open the PR.
   - `merge` in a list with no `pr`: in the main worktree, run `git merge --ff-only <branch>` on the
     trunk, then push the trunk to `origin`, with no question. For stacked branches, use the top
     branch. If a fast-forward is not possible, restack on the trunk and run the tests of the
     changed code first. Do not push the work branch, do not write a PR draft, and never force push
     the trunk. If the work had no review, ask me before the merge.
6. Read the `Ruling:` lines of the open findings file. Then, after step 5, delete the plan workspace
   of step 4. Delete only that path.
7. In the final reply, list word for word the `Ruling:` lines of step 6, and the lines of the
   `## Deviations` section of the plan or the spec.

- Effort and model: pick each subagent's effort and model for its task. State each choice with a
  one-sentence reason.
- Outside a git repo, save the changed files before the review as the user's instructions tell. They
  also tell what replaces the clean working tree. With no such rule, there is no review: end with
  the changed files and the check results.
- If you cannot start subagents, run each step in the main session.
