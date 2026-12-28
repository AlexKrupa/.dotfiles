---
name: mine-prs
description: Use when the user asks to mine reviewer comments on merged PRs or MRs of this repo for repeated topics.
disable-model-invocation: true
argument-hint: "[MR count or start date, for example \"last 20\"]"
allowed-tools:
  - Bash(${CLAUDE_SKILL_DIR}/prs.sh *)
---

# mine-prs

Finds topics that reviewers keep raising in the merged PRs of the current repo, and writes them to a
findings file. Then it proposes repo instructions so that the agent gets these things right before
review. It writes only the instructions that the user approves. "PR" means a pull request or a merge
request.

Read `~/.config/agents/references/mining.md` first. It covers the limits, the repeat rules, the
findings format, and the approval steps. This file covers what is specific to PRs.

## 1. Extract the remarks

Turn the user's request into options for the helper script:

| Request                             | Options                 |
| ----------------------------------- | ----------------------- |
| nothing                             | `--limit 50`            |
| "last 20 MRs"                       | `--limit 20`            |
| "since 2 months", "since October 1" | `--since <YYYY-MM-DD>`  |
| "again", "all", "re-mine"           | `--all` (ignores state) |

```bash
<skill folder>/prs.sh extract <options>
```

The script uses `glab` (GitLab). It reads the merged MRs of the current repo, newest first, and
skips MRs that an earlier run already read. It removes system notes, bots, and threads that the MR
author started. It prints the path of the candidates file and the counts. If it read 0 MRs, tell the
user and stop. If the exit code is 4, give the user the error message and stop.

Each line in the candidates file is one thread:

- `body`: the first comment of the reviewer. `author` is the reviewer.
- `replies`: the replies in the thread, including those from the MR author.
- `path`, `line`: the commented code. Both are `null` for a comment that is not on a line.
- `changed`: `yes`, `no`, or `unknown`. `yes` if a later push changed the commented lines or the
  author applied a suggestion. `unknown` if the script could not determine it.
- `mine`: `true` if the current user wrote the MR.

Read the whole file, in parts if it is large.

## 2. Find and group the topics

A remark is a comment that asks for, proposes, or questions a choice in the code or in the work.
Remarks come in many forms:

- request: "please rename this", "this must be private"
- nit: "nit: trailing comma"
- suggestion: a `suggestion` block, "maybe extract this?"
- question: "why not `when` here?"
- thought: "at some point we can ..."
- reminder: the remark points to a convention, a doc, or a habit of the team. Examples: "per
  `docs/architecture.md`", "see CONTRIBUTING", "we always ...", "reminder: ...". A reminder points
  to a rule that people know, but that is not written down where the author would look.

Ignore:

- praise, "LGTM", and replies that only say thanks or "done"
- remarks about the logic of one MR only ("off by one here"), because they will not apply again
- questions that only ask for information about the MR

Put remarks that ask for the same convention in one group, even if the words, the form, or the
reviewer differ. Then apply "Repeats" from the reference. Each remark is one signal, and each MR is
one source.

Rate each remark. A remark with `changed: yes`, or with a reply where the author agrees, is a strong
signal. A remark that nobody answered is a weak signal. If the author disagreed and did not change
the code, keep the remark and mark the finding as disputed. Sort the findings by count, then by the
number of strong signals.

## 3. Write the findings file

Write `~/.ai/<repo>/mined/YYYY-MM-DD-prs.md` in the format of the reference. Get the dir from the
"mined dir" line of the script. Use these values:

- Title: `# Mined review remarks: merged PRs, <date>`
- Counts line: `MRs: 50 read, more over the limit: no. Remarks: 120.`
- IDs: the MR reference, for example `!101`.
- Status: if an author disagreed, add `, disputed (!105)`.
- Evidence lines: the MR, the reviewer, the kind, the change signal, and a short exact quote. Add
  `(mine)` for the MRs of the current user. For example:

  ```markdown
  - !101 kim, nit, changed: "please use our `AppLogger` instead of `Log.d`" (mine)
  - !105 kim, question, not changed, author disagreed: "I would prefer a `when` here"
  ```

For a group of reminders, the proposed rule should state the convention itself. If a doc describes
it, the rule should point to that doc. If no doc in the repo does, tell the user that the team docs
may be a better place for it later. The target is still the one described in the reference.

Then save the state:

```bash
<skill folder>/prs.sh save-state
```

## 4. Propose the targets and get approval

Follow "Targets and approval" in the reference.
