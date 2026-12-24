# Workflow

The task says what to achieve. This workflow says how, also when the task says "fix it" or a general
rule says to continue. The result of a phase is for the user and for later sessions, so finish it
before the next phase, also if you do not need it yourself. Read the skill of each phase when the
phase starts.

| Term        | Question                   | Values                                                                                                                    |
| ----------- | -------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| workspace   | What is the workspace for? | `hub`, `work`                                                                                                             |
| ownership   | Whose code is it?          | `mine` (I push), `theirs` (I give feedback)                                                                               |
| kind        | What sort of work is it?   | `change`, `problem`, `question`                                                                                           |
| entry phase | How does the work start?   | `design` (change), `diagnose` (problem), `probe` (question)                                                               |
| phase       | Where is the work now?     | `design`, `diagnose`, `probe`, `spec`, `plan`, `implement`, `review`, `pr-draft`, `report`, `watching`, `stopped`, `done` |
| size        | How much process?          | `trivial`, `bounded`, `architectural`                                                                                     |

The active adapter is the folder `<adapter>/` next to this file.
`watchd config get workflow.adapter` prints `<adapter>`. The skill of a phase is the output of
`watchd config get phases.<phase>`: the skill of the config or of `phases.toml` of the adapter, or
the wrapper skill that the config maps it to. Do not read `phases.toml` yourself. Before the entry
phase, read the adapter's `rules.md`. Its rules override the skills and the SessionStart hooks of
all workflow plugins.

`<artifacts>` in the workflow files and skills is the artifact folder of the repo, the output of
`../bin/artifacts-root.sh`, relative to this file. If the user's instructions tell how to get the
name of the repo, give that name as the argument.

- `classify`: pick the kind from the first prompt of the work. If the kind is not obvious, ask me.
  Record it with `watchd kind <kind>`. If a route prompt gives the kind, record it with no question.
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
- `mine` work ends with a PR. If it has no code, it ends with a report in `<artifacts>/reports/`.
  `theirs` work ends with feedback.
- If a PR exists, skip `pr-draft`.
- The kind can change until a spec or a report exists. After that, only I change it. A question that
  leads to code starts a new work. If I ask, the same work continues as a `change` from `design`.
- A test that fails during `implement` does not change the kind.
- After I approve the design or the diagnosis in the conversation, run the spec-to-draft pipeline
  below with no stop, unless I say otherwise.
- Plan for vertical slices for tasks within an architectural boundary. A small E2E functional
  capability is better than a non-functional layer.
- Git: in `mine` work, commit during `implement` with no question, for each size, also with no plan
  or spec. Each commit is a vertical slice that has value alone. Do not leave finished work
  uncommitted at the end of a turn. The file of the PR draft is permitted.

## Spec-to-draft pipeline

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
   - The subagent reads the `SKILL.md` of the skill that `watchd config get phases.review` prints,
     in the agent's skills folder, and follows it in auto mode. It reads the file because a skill
     tool refuses a skill with `disable-model-invocation`. The review skill starts its own
     reviewers.
   - Give it the plan or spec path. If the adapter has `open-findings.sh`, run
     `open-findings.sh '<plan path>'` first. Its first output line is the plan workspace. The second
     line is the open findings file. Give the subagent the open findings file.
   - With a `## Branches` section, check out the last branch first. Tell the subagent to use stack
     mode, with the first branch as the bottom branch.
   - Tell it to report the verdict and the review file path. Then, in a git repo, run
     `watchd artifact review <review file>`, because the main session's hooks can miss a subagent's
     writes.
5. PR draft: if the verdict is "ready to push", run the skill that
   `watchd config get phases.pr-draft` prints. If a finding needs my decision, or the validation
   failed, ask me, apply the fixes, then run the skill.
   - With a `## Branches` section, run it once for each branch, bottom first. Check out each branch
     before its run, and the top branch at the end.
   - If the skill stops at its preflight (no git repo, mainline branch), end with the review reply.
6. Read the `Ruling:` lines of the open findings file. Then, after the PR draft or a stop at its
   preflight, delete the plan workspace of step 4. Delete only that path.
7. In the final reply, list word for word the `Ruling:` lines of step 6, and the lines of the
   `## Deviations` section of the plan or the spec.

- Effort and model: pick each subagent's effort and model for its task. State each choice with a
  one-sentence reason.
- Outside a git repo, save the changed files before the review as the user's instructions tell. They
  also tell what replaces the clean working tree. With no such rule, there is no review: end with
  the changed files and the check results.
- If you cannot start subagents, run each step in the main session.
