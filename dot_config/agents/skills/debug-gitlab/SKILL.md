---
name: debug-gitlab
description:
  Use when a GitLab pipeline, job, or merge request pipeline failed and the cause is not known -
  by pipeline, job, or MR URL, by branch, or on the current branch. Also use for a failed pipeline
  event during a watch.
argument-hint: "[pipeline-url | job-url | mr-url | branch] (none: current branch)"
allowed-tools:
  - Bash(~/.config/agents/watchd/bin/gitlab-pipeline.sh *)
---

# debug-gitlab

Finds the root cause of a failed GitLab pipeline, job, or merge request. It does not change GitLab.
Output: one Markdown report in the reply.

An empty argument means "the failed pipeline on the current branch".

## GitLab data

Use the `gitlab` skill for all GitLab fetches: the `gitlab-pipeline.sh` subcommands, the `$GL`
binding, the JSON fields, the exit codes, and the trace rules.

## Prerequisites

Run `"$GL" check`. If the exit code is `4`, show the printed line to the user and stop. This skill
needs the git repo to find the current branch and for the checkout step of the repo-context
analysis. Only the checkout step stops on a dirty worktree.

## Input resolution

Run `"$GL" resolve <input>`. Use the field values of its output unchanged in the report header.

Exit codes:

- `2` - not found: no pipeline, no test report, or an empty trace. Write in the report what is
  missing. Do not retry.
- `5` - network or API failure. Retry one time. If it fails again, tell the user.

## Failure signals - cheapest first

Get the signals in this sequence. Stop when the cause is clear. Most failures do not need the raw
trace.

1. **`failure_reason` for each failed job:** `"$GL" failed-jobs <pipeline_id>`. Only the verdicts
   `needs-analysis` and `unknown` need step 2 or step 3. For all other verdicts, write the report
   and do not get the trace.
2. **Pipeline test report (for jobs that ran tests):** `"$GL" test-failures <pipeline_id>`. If it
   exits `2` (no test report), go to step 3.
3. **Raw trace - only if step 1 and step 2 do not find the cause:** `"$GL" signals <job_id>` for
   each failed job.

## Classification

Give each failed job one class:

- **code** - an assertion, compile error, lint error, or test failure in a file that the branch
  changed.
- **config** - `.gitlab-ci.yml`, a Dockerfile, an image tag, a missing CI variable, or a wrong
  runner tag.
- **infra** - a runner timeout, `dial tcp`, a 5xx from a registry or dependency mirror, OOM, or a
  full disk.
- **dependency** - an upstream package is not available, lockfile drift, registry auth, or an
  npm 404.
- **flaky** - use only when the log shows the symptom (a timing-dependent assertion, an intermittent
  network error), or when the same test failed one time and passed on a clean retry. If you are not
  sure, use `code` or `infra`.

Give each failed job one action: `retry`, `fix-in-repo`, `escalate`, or `wait-and-retry`.

For a job that step 1 closed without analysis, use the script `verdict`:

- `infra`, `infra-stall`, `api-hiccup` - class `infra`, action `retry`.
- `hit-timeout` - class `infra`, action `retry`. The cause tells the user to increase the job
  timeout if the retry also times out.
- `upstream-failed` - the class and the action of the failed upstream job.

## Report

````markdown
# GitLab failure report

**Verdict:** <one line: retry safe | fix needed in repo | infra issue, not your code | mixed>

## Context

- Project: <group/project>
- MR: !<iid> "<title>" by @<author> - <web_url> (or "no MR for branch <b>")
- Branch: <source> -> <target>
- Pipeline: #<id> <status> - <web_url>
- SHA: <short>
- Failing jobs: <n> of <total>

## Failures

### <job-name> (#<job-id>, stage: <stage>) - <web_url>

- Cause: <one sentence>
- Where: <step name or trace line N>
- Class: code | config | infra | dependency | flaky
- Action: retry | fix-in-repo | escalate | wait-and-retry
- Evidence (trace at `/tmp/gl-trace-<job-id>.log`):

  ```
  <<= up to ~20 lines of relevant trace =>>
  ```

## Suggested next step

<one short paragraph: retry command, the fix, or "wait for upstream X">
````

## Repo-context analysis (when the log is not sufficient)

If the failed pipeline is on trunk, the current branch is not trunk, and it has no commits above
trunk, do not check out. Start at step 4 in the current worktree.

1. Run `git status --porcelain`. If the output is not empty, stop and tell the user: "uncommitted
   changes present - commit or stash and re-run". Do not stash.
2. Run `git fetch <remote> <source_branch>`, then `git checkout <source_branch>`. `<remote>` is
   `origin` by default. If there is more than one remote, use the remote of the MR's project (from
   `web_url`).
3. Tell the user that the worktree is now on the source branch.
4. Do the analysis again with file access. Examine the files that the trace names. Run the failed
   command locally if it is fast and deterministic.
5. Add a "Repo evidence" sub-bullet below the related failure in the report.

## Hard constraints

- No commits, amends, rebases, or pushes. Only one checkout is permitted: the source branch of the
  failed pipeline ("Repo-context analysis").
- No `glab ci retry`, `glab ci cancel`, `glab mr create / update / merge / approve / note`, and no
  `glab issue` write subcommands.
- No API `POST`, `PUT`, or `DELETE`.

## Red flags - stop and think again

- You are about to run `glab ci retry` because the log "looks like a flaky test". Recommend the
  retry in the report. The user runs it.
- You go to the raw trace before you check `failure_reason` and the test report. Cheap signals come
  first.
- You do not resolve the MR because the user gave a job URL. Always show the pipeline and the MR.
- You put more than about 20 lines of trace for one failure into the report.
- You check out a branch and do not tell the user. Always tell the user and make sure that the
  worktree is clean first.
- You use `flaky` with no log evidence. If you are not sure, use `code` or `infra`.
- There is more than one open MR for the branch, and you selected one without a question. Ask.
