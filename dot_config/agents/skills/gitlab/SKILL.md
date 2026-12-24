---
name: gitlab
description:
  Use when a task needs GitLab data - a merge request, its discussions, a pipeline, a job, or a job
  trace. Also use for a GitLab MR, pipeline, or job URL, or a `!<number>` reference. Read-only.
allowed-tools:
  - Bash(~/.config/agents/watchd/bin/fetch-gitlab-mr.sh *)
  - Bash(~/.config/agents/watchd/bin/gitlab-pipeline.sh *)
---

# gitlab

Gets GitLab data with two helper scripts. `fetch-gitlab-mr.sh` gets MRs and their discussions.
`gitlab-pipeline.sh` gets pipelines, jobs, test reports, and traces. This skill tells only how to
get the data. The calling skill or the task decides what to do with it.

## Rules

- Use the scripts, not direct `glab mr view`, `glab api .../discussions`, or `glab mr list` calls.
  Direct calls give a different JSON format than the scripts.
- Read-only: no `glab` write subcommands and no API `POST`, `PUT`, or `DELETE`, unless the calling
  skill permits a write.
- The working directory is not the skill directory. Run each script by its absolute path. Shell
  variables do not persist between Bash calls. Start each command that uses `$FMR` or `$GL` with the
  binding:

  ```sh
  FMR=~/.config/agents/watchd/bin/fetch-gitlab-mr.sh
  GL=~/.config/agents/watchd/bin/gitlab-pipeline.sh
  ```

- Values from script output, for example `$iid` or `$clone`, are literal values. Write them into
  each later command.
- The script headers have the usage. Do not repeat inline what a script does.
- `GITLAB_API_TOKEN` is not a prerequisite. If the token exists, the API fallback of the scripts
  uses it.

## Exit codes

Both scripts use the same codes: `0` ok, `1` usage or parse error, `2` not found, `3` ambiguous, `4`
missing tool or auth, `5` network.

- `3`: more than one open MR for the branch, or more than one clone. The script prints the
  candidates on stderr. Show them and ask the user to select one: an MR by iid, or a clone.
- `4`: show the printed line to the user and stop.
- `1`, `2`, and `5`: do what the calling skill tells. With no such rule, stop with one line and do
  not retry.

## Merge requests: `fetch-gitlab-mr.sh`

- `"$FMR" preflight` - runs the prerequisite checks in fail-fast order: `glab` and `jq` are
  installed, and `glab` is authenticated. Prints `ok`, or stops with one line and a non-zero exit
  code.
- `"$FMR" resolve "<input>"` - the input is an MR, pipeline, or job URL, a numeric iid, a branch
  name, or empty (the current branch). JSON: `iid`, `title`, `project_path`, `source_branch`,
  `target_branch`, `web_url`, `state`, `draft`, `labels`, `author`, `assignees`, `pipeline_status`,
  `description`. If the MR has no head pipeline, for example a draft or a new push,
  `pipeline_status` is `"n/a"`. This is not an error.
- `"$FMR" locate <project>` - prints the local clone of `project`. If the remote of the current repo
  matches, it prints the current repo. Else, it prints the one match below `~/src`.
- `"$FMR" fetch <source> [<target> [project]]` - run it in the clone. It fast-forwards the local
  `<source>` to the MR tip with no checkout. It keeps unpushed local commits and stops on
  divergence. With `<target>`, it updates `refs/remotes/<remote>/<target>` and does not write the
  local `<target>`. If there is more than one remote, it uses the remote whose URL matches
  `project`. JSON: `remote`, `source_branch`, `target_branch`, `target_ref` (`<remote>/<target>`).
- `"$FMR" discussions <iid> [project]` - a JSON array of normalized threads, without the threads
  that have only system notes. Fields: `id`, `individual_note`, `resolvable`, `resolved`,
  `note_count`, `authors`, `first_body` (at most 280 characters), `files`.
- `"$FMR" diff-check <iid> [target]` - compares the files in `<remote>/<target>...HEAD` with the
  files of the MR. If they are the same, it exits `0`. Else, it exits `1` with the file difference
  on stderr. Give the resolved `target_branch` to save a `glab mr view` call.

## Forge-neutral PR data

A calling skill can ask for PR data in forge-neutral terms. A PR is an MR. Get the data with these
steps, in this order. The calling skill can do its own steps between two steps.

1. `"$FMR" preflight`. If the exit code is not `0`, show the line and stop.
2. `"$FMR" resolve "<input>"` - the PR. If there is more than one open MR for the branch, do not
   select one: ask the user (exit code `3`). The fields map as follows:

   | PR            | `resolve` field   |
   | ------------- | ----------------- |
   | number        | `iid`             |
   | URL           | `web_url`         |
   | draft flag    | `draft`           |
   | CI status     | `pipeline_status` |
   | source branch | `source_branch`   |
   | target branch | `target_branch`   |
   | project       | `project_path`    |

   The title, description, state, labels, and author have the same names.

3. `"$FMR" locate "<project_path>"` - the local clone.
4. `cd <clone> && "$FMR" fetch "<source_branch>" "<target_branch>" "<project_path>"` - the update of
   the branches. It gives `remote` and `target_ref`.
5. `"$FMR" discussions "<iid>" "<project_path>"` - the threads. The script removes the threads that
   have only system notes: label and assignee changes, pipeline status messages, and WIP changes.
   The note count is `note_count`, and the first body is `first_body`.
6. Optional: `"$FMR" diff-check "<iid>" "<target_branch>"` - the file check. Exit code `1` means
   that the files are different.

## Pipelines and jobs: `gitlab-pipeline.sh`

With no `project_path`, the script uses the glab remote of the repo.

### `"$GL" check`

Runs the checks in fail-fast order: local checks first, network checks last. It prints one line for
each check:

- `git-repo` - fails with "not in a git repo".
- `glab` / `jq` - if the tool is missing, fails. The script uses `jq` to select JSON fields.
- `glab-auth` - fails with "glab not authenticated, run `glab auth login`".
- `GITLAB_API_TOKEN: present|absent` - a note only. If `glab api` cannot get to the project, `trace`
  and `signals` use the token for a `curl` fallback.
- `worktree: clean|dirty` - a note only.

Exit code `4` means that a prerequisite failed.

### `"$GL" resolve <input>`

The input can be:

- empty - the failed pipeline of the current branch
- a pipeline URL (`.../-/pipelines/<id>`)
- a job URL (`.../-/jobs/<id>`) - the script finds the parent pipeline
- an MR URL (`.../-/merge_requests/<iid>`) - the script uses `head_pipeline`. If there is no head
  pipeline, it uses the most recent pipeline.
- a branch name - the same as empty, for the named branch

The script rejects a bare numeric id because it is ambiguous. Ask the user for the URL.

The output is one JSON object:
`{project_path, pipeline_id, sha, status, ref, source_branch, target_branch, web_url, mr_iid}`. If
the branch has no open MR, `mr_iid` is `null`.

### `"$GL" failed-jobs <pipeline_id>`

Prints an array of
`{id, name, stage, failure_reason, allow_failure, web_url, started_at, finished_at, duration, verdict, action}`.
The script sets `verdict` and `action` from `failure_reason`. The table is for reference only. Do
not apply it yourself.

| `failure_reason`             | `verdict`         | `action`               |
| ---------------------------- | ----------------- | ---------------------- |
| `script_failure`             | `needs-analysis`  | `analyze`              |
| `stuck_or_timeout_failure`   | `infra-stall`     | `retry`                |
| `runner_system_failure`      | `infra`           | `retry`                |
| `job_execution_timeout`      | `hit-timeout`     | `retry-or-raise-limit` |
| `api_failure`                | `api-hiccup`      | `retry`                |
| `missing_dependency_failure` | `upstream-failed` | `fix-upstream`         |
| `scheduler_failure`          | `infra`           | `retry`                |
| `archived_failure`           | `infra`           | `retry`                |
| null or unknown              | `unknown`         | `analyze`              |

### `"$GL" test-failures <pipeline_id>`

Prints only the failed JUnit cases as
`{name, classname, file, execution_time, system_output, stack_trace}`. `system_output` and
`stack_trace` each have a limit of 800 characters. Exit code `2` means that the pipeline has no test
report.

### `"$GL" signals <job_id>`

Downloads the trace to `/tmp/gl-trace-<job_id>.log`. If `glab api` cannot get to the project, it
uses `curl` with `GITLAB_API_TOKEN`. Then it prints these parts of the trace:

- the trace path
- `tail`: the last 200 lines
- hot lines with line numbers: error, fail, exception, fatal, panic, traceback, killed, non-zero
  exit. The last 60 hot lines.
- step boundaries: `$ <command>` lines, with ANSI reset codes removed

The full log stays on disk. Only these parts go into the context.

To see the lines around hot line N, run `sed -n '<N-15>,<N+5>p' /tmp/gl-trace-<job_id>.log`.

For more than one job, run the `"$GL" signals` calls in parallel: one message with one Bash call for
each job.

### `"$GL" trace <job_id>`

Prints only the trace path, with no parts. If you need the raw file for a different reason, use it.

### `"$GL" failed-logs <pipeline_id>`

Prints the `failed-jobs` output, then the `signals` of each job with the verdict `needs-analysis` or
`unknown`.

### Traces

- Never `cat` or `Read` the full trace file. Use `tail`, `grep`, or `sed` to get parts.
- Never use `glab ci trace` for analysis. It puts the full log into the conversation. If the user
  wants to watch a running job, `glab ci trace` is permitted.
