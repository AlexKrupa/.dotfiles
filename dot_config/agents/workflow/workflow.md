# Workflow

The task says what to achieve. This workflow says how, also when the task says "fix it" or a general
rule says to continue. The result of a phase is for the user and for later sessions, so finish it
before the next phase, also if you do not need it yourself. Read the skill of each phase when the
phase starts.

| Term | Question | Values |
| --- | --- | --- |
| workspace | What is the workspace for? | `hub`, `work` |
| ownership | Whose code is it? | `mine` (I push), `theirs` (I give feedback) |
| kind | What sort of work is it? | `change`, `problem`, `question` |
| entry phase | How does the work start? | `design` (change), `diagnose` (problem), `probe` (question) |
| phase | Where is the work now? | `design`, `diagnose`, `probe`, `spec`, `plan`, `implement`, `review`, `pr-draft`, `report`, `watching`, `stopped`, `done` |
| size | How much process? | `trivial`, `bounded`, `architectural` |

The skills of each phase are in `phases.toml` of the active adapter,
`~/.config/agents/workflow/<adapter>/`. `watchd config get workflow.adapter` prints `<adapter>`.
Before you run a skill of `phases.toml`, resolve it with `watchd config get skills.<skill>`: the
config can map it to a wrapper skill.
Before the entry phase, read `rules.md` of the adapter. Its rules override the skills and the
SessionStart hooks of all workflow plugins. The `exec` skill runs the plan execution and the
review.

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
- `mine` work ends with a PR. If it has no code, it ends with a report in
  `~/.ai/<repo-name>/reports/`. `theirs` work ends with feedback.
- If a PR exists, skip `pr-draft`.
- The kind can change until a spec or a report exists. After that, only I change it. A question
  that leads to code starts a new work. If I ask, the same work continues as a `change` from
  `design`.
- A test that fails during `implement` does not change the kind.
- Spec-to-draft pipeline: after I approve the design or the diagnosis in the conversation, run
  these steps with no stop, unless I say otherwise.
  1. Save the spec. For a bounded size, the spec is short: goal, approach, files, tests. A diagnosis
     is saved as the spec with its own content: cause, fix, regression test. Do not ask me to
     review it. Ask only about content that the conversation did not agree on.
  2. Architectural:
     1. Write the plan. Do not ask for a plan review or an execution mode.
     2. Read `~/.config/agents/skills/exec/SKILL.md` and follow it with the saved plan
     3. `exec` does the review and the PR draft
  3. Bounded:
     1. Implement the spec with commits, with no plan
     2. Read `~/.config/agents/skills/exec/SKILL.md`, section "Review handoff", and follow it with
        the spec path. A fresh session does the review and the PR draft.
- Plan for vertical slices for tasks within an architectural boundary. A small E2E functional
  capability is better than a non-functional layer.
- Git: in `mine` work, commit during `implement` with no question, for each size, also with no plan
  or spec. Each commit is a vertical slice that has value alone. Do not leave finished work
  uncommitted at the end of a turn. The `draft-pr` file is permitted.
- After the last task of a plan execution, in place of the final review and the finish of the
  plugin: read `~/.config/agents/skills/exec/SKILL.md`, section "Review handoff", and follow it
