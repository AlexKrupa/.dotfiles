# Mining: shared rules

Rules for the `mine-*` skills. A mining skill reads one source (sessions or PR comments), finds
recurring topics, writes a findings file, and proposes repo instructions. The skill explains how to
extract the data and what counts as a signal. This file covers everything else.

## Limits

- Write only to `~/.ai/<repo>/mined/` and to the target file of an approved finding.
- Do not edit global files: `~/.config/agents/*`, the global agent instruction file, global rules,
  global skills. If a finding applies to all repos, tell the user and let them edit the global file.
- Do not write to agent-specific rule folders, for example `.claude/rules/`. Other agents do not
  read them.
- If `~/.config/agents/bin/ai-workspace.sh` prints `_no-repo`, stop.

## Repeats

A finding needs at least 2 signals from at least 2 sources (sessions or PRs). Put single signals in
"Seen once".

Read the "Seen once" sections and the decisions in earlier findings files for the same source, in
`~/.ai/<repo>/mined/`. A signal that matches an earlier "Seen once" entry is a repeat. If an earlier
file marks a finding as skipped, do not propose it again, but mention it if the signal came up
again.

For each finding, search the `CLAUDE.md`, `CLAUDE.local.md`, and `AGENTS.md` files in the repo for a
rule that already covers it. If there is one, people or agents are ignoring it. Propose a more
specific rule to replace it instead of adding a second one. If only a project doc (for example
`docs/`, `CONTRIBUTING.md`) has the rule, the proposed rule should point to that doc.

## Findings file

Path: `~/.ai/<repo>/mined/YYYY-MM-DD-<source>.md`. If the file exists, add `-2`, `-3`, and so on.

Use this format. Write in ASD-STE100 Simplified Technical English. Quote people exactly. The source
skill defines the IDs and the evidence lines.

```markdown
# Mined <signals>: <source>, 2026-10-16

<Source counts>. Period: 2026-09-01 - 2026-10-15.

## 1. Run Gradle in quiet mode

- Count: 3 in 2 <sources> (`<id>`, `<id>`)
- Status: new
- Target: `<the local agent instruction file of the repo>`
- Decision: pending
- Evidence:
  - <evidence line>
  - <evidence line>
- Proposed rule: Run Gradle commands with `-q`. Remove `-q` only to debug a failure.

## Seen once

- <evidence line>
```

Status is `new` or `rule exists (<file>:<line>)`. If no finding has 2 or more signals, write only
the header and "Seen once".

## Targets and approval

By default, the target is the repo's local agent instruction file, in the root of the current
worktree. Other targets:

- If all the evidence is about one subdirectory: the local agent instruction file in that
  subdirectory.
- If the status is "rule exists": the existing rule.
- If the finding applies to all repos: the global instructions. Do not edit them. Give the user the
  rule text.
- Outside a git repo there is no target. Do not write anything. Give the user the rule text.

Show the findings in the chat as a numbered list: title, count, proposed rule, target. Ask the user
to answer each one with yes, no, or an edited text. Ask in the reply, not with a question tool. The
last line of the reply is `` 📄 Findings: `<path>` ``.

Before you write, run `git ls-files --error-unmatch <target>`. If git tracks the target, tell the
user that the team will see the rule, and ask again. If you are in a linked worktree, tell the user
that an untracked local agent instruction file exists only in that worktree.

Write the approved rules in the style of the target file. Then set `Decision` in the findings file
to `approved`, `edited`, or `skipped`. The last lines of the reply are `` 📄 Findings: `<path>` ``,
then the changed files in the format of the output style.
