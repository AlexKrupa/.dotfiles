---
name: probe
description: >-
  The probe phase of the workflow. Answers a question with research, a measurement, or a throwaway
  POC, and writes a report. Use when the workflow or the user calls it.
argument-hint: "[question]"
disable-model-invocation: true
---

# probe

Answers a question. The result is a report, not code to keep.

1. Work out what the question is and what would count as an answer. If both are clear, state them in
   one sentence and start. Otherwise, interview the user as described in
   `~/.config/agents/skills/workflow/interview.md`.
2. Use the cheapest method that gives a reliable answer: read primary sources, run something,
   measure it, or build a POC.
3. Save the report to `<artifacts>/reports/YYYY-MM-DD-<optional-ticket-id>-<topic>.md`.
   `~/.config/agents/workflow/workflow.md` explains how to get `<artifacts>`. Reply with the answer
   and the recommendation.

## POC

- Build only what you need to answer the question. A POC does not need a spec, a plan, a review, or
  a PR. Write a test only if it helps to answer the question.
- Build it on the work branch, never on trunk. Outside a git repo, use a scratch folder.
- Commit it as a single commit just before you save the report. Do not push it. Follow the commit
  convention of the project and put "POC" in the subject, for example `[ABC-123] POC: retry queue`.
  If there is no convention, use `poc: <topic>`.

## From a probe to a change

If the answer leads to code, end the reply with a decision statement that proposes to continue this
work or split it. Follow "Continue or split" in `~/.config/agents/skills/workflow/interview.md`.

- Continue: the work continues as a `change` from the design phase. During the design, decide
  whether to keep, change, or revert the POC commit, and include the decision in the summary.
- Split: the task text of the new work refers to the report path and the POC commit SHA.

## Report

```markdown
# <Question>

## Answer

<the answer and the recommendation>

## Evidence

<the findings, each with its source, command, or measurement>

## Options

<a table of pros and cons, only for a comparison>

## Limits

<what this probe did not examine>

## POC

<the commit, how to run it, and what it leaves out, only if there is one>
```
