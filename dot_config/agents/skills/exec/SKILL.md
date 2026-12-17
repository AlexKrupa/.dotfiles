---
name: exec
description: >-
  Use when the user runs /exec after a plan handoff of the workflow. Also use when the
  workflow pipeline starts a saved plan, when a plan execution or a bounded change ends, and for
  `/exec review <plan or spec>`.
argument-hint: "[keep] [mode] [low | medium | high | xhigh | max] [review <effort>]"
disable-model-invocation: true
allowed-tools:
  - Bash(${CLAUDE_SKILL_DIR}/exec.sh *)
  - Bash(watchd config get workflow.adapter)
  - Bash(~/.config/agents/workflow/*/open-findings.sh *)
---

# exec

Runs a plan of the workflow in two phases. Each phase has its own session in the same
multiplexer pane. `execution.md` in the adapter folder `~/.config/agents/workflow/<adapter>/` has
every part that depends on the adapter: the plan handoff, the execution skills, the end of the
execution, and the open findings. Get `<adapter>` with `watchd config get workflow.adapter`.

1. Execution: implements the plan. A helper script sets the effort and submits the execution
   command of the adapter with the plan path. The script first clears this agent session, unless the
   skill arguments have `keep`.
2. Review: the skills of the `review` and `pr-draft` phases in `phases.toml` of the adapter. After
   the last task, the execution session follows "Review handoff". The script clears the session
   and submits `/exec review <plan>`. A clear gives the review a full context, because
   auto-compact is off and a full context stops the session.
   The review skill replaces the final review of the execution skill. Two reviews of the
   whole branch find mostly the same issues.

There are three callers:

- The user runs `/exec` in place of a reply to the plan handoff. This means that the user
  approved the plan.
- The pipeline in `~/.config/agents/workflow/workflow.md` tells the agent to follow this skill
  after the plan skill saves the plan. The user approved the spec, and that is also the
  approval of the plan. There is no handoff reply from the user.
- The prompt is `/exec review <plan or spec>`. Read `review.md` in the skill folder and follow it
  with the path. Do not do the other sections of this file.

Input: the skill arguments can contain `keep`, a mode of the adapter, an effort level, and
`review <effort>`. All are optional.

## Prerequisites

The session runs in a herdr pane or a Rex pane. The script checks it.

## Steps

1. Plan path. Run `watchd config get workflow.adapter` to get `<adapter>`. Read
   `~/.config/agents/workflow/<adapter>/execution.md`. Find the last plan handoff in the
   conversation. In the pipeline, use the plan that the plan skill saved in this session. If there
   is no plan path, reply "No plan handoff in this conversation." and stop. Else, read the plan.
2. Mode. Read the mode rule in `execution.md`. If the `modes` of `execution.sh` has one mode, skip
   this step.
3. Effort. If the skill arguments have an effort, use it. Else, if `execution.md` has an effort
   rule, use that rule. Else, use these rules. The plan did the design, so the executor needs less
   reasoning:
   - `medium`: most steps are exact. They give the full code, or a mechanical edit at a named
     location, and the commands.
   - `high`: most steps leave design choices open, or one step needs design work or an
     investigation that the plan does not contain.
   - Do not pick `low`: a failing test needs reasoning. Do not pick `xhigh` or `max`: the plan
     already contains the design.
4. Review effort: the value after `review` in the skill arguments, else `medium`. The review
   session sends the audit to subagents and applies fixes from their reports, so it needs little
   reasoning.
5. Run `printenv NONO_CAP_FILE`. If it prints a path, this session runs in a `nono` sandbox.
6. Run the script. Add `--fresh` unless the skill arguments have `keep`:

   ```sh
   <skill folder>/exec.sh [--fresh] [<mode>] <effort> <review effort> '<plan path>'
   ```

   With a single-mode adapter, leave out `<mode>`.

   In a `nono` sandbox, run it as a background task. `nono` blocks `herdr` calls from a detached
   helper. There, the script runs its helper in the foreground of the background task. Then read
   the output file of the task once. If the file is empty, read it again. A first line
   `<label> - <effort> - <plan>` is exit `0`. A line that starts with `exec:` is exit `1`.

   If the script exits `1` with "exec: this session does not run in a multiplexer pane", use the
   execution skill of the mode from `~/.config/agents/workflow/<adapter>/execution.md` in this
   session, with the plan path. Before that, tell it in one line: "No multiplexer pane: the plan
   runs in this session, with the effort of this session." After the last task, do the end of
   execution of the adapter. Then do "Review handoff". This fallback ends the steps. Do not do
   step 7.
7. Report the result, then end the turn. The script waits until the turn ends, so the turn has no
   more tool calls after the report.
   - Exit `0`: the stdout line, then one line per decision: `Mode: <mode> - <how>.`,
     `Effort: <effort> - <how>.`, and `Review effort: <effort> - <how>.` With a single-mode
     adapter, leave out the `Mode:` line. For each decision, `<how>` is "from the argument" or
     "<reason>". Each reason is one sentence. Then, without `keep`: "This session clears after this
     turn." With `keep`: "The plan command starts after this turn." Then: "Do not type in this
     pane until the plan command shows."
   - Exit `1`: the stderr text, word for word.

If the plan command does not show, the log is `${TMPDIR:-/tmp}/exec.log`. The user can send the
command by hand. If the skill arguments have no `keep`, the user first clears the session.

## Review handoff

Two sessions do this:

- The execution session of a plan, after the last task. It does this in place of the final review
  and the finish of the execution skill. Do not delete the plan workspace: the review
  session reads the deferred findings and the rulings in its ledger.
- The session of a bounded change, after the implementation. The path is the spec path.

The review in a fresh session is independent of the session that wrote the code. The inputs are
the plan or spec path and the review effort. If the prompt gave no review effort, use `medium`.

1. With a plan, make sure that all tasks of the plan are done. Make sure that
   `git status --porcelain` is empty. The review skill stops on a dirty working tree, and after the
   clear no session knows the reason for the changes. If the tree is not clean, stop and show the
   paths.
2. Run `printenv NONO_CAP_FILE`, then run the script with the rules of step 6:

   ```sh
   <skill folder>/exec.sh review <review effort> '<plan or spec path>'
   ```

   If the script exits `1` with "exec: this session does not run in a multiplexer pane", read
   `review.md` in the skill folder and follow it in this session.
3. Report the result, then end the turn:
   - Exit `0`: the stdout line, then "This session clears after this turn." Then: "Do not type in
     this pane until the review command shows."
   - Exit `1`: the stderr text, word for word.
