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

1. Find the question, and what makes it answered. If both are clear, say them in one sentence and
   start. Else, interview the user with the rules of `skills/workflow/interview.md` in the folder
   that `watchd root` prints.
2. Use the cheapest method that gives a reliable answer: read primary sources, run something,
   measure it, or build a POC.
3. Save the report to `<artifacts>/reports/YYYY-MM-DD-<optional-ticket-id>-<topic>.md`.
   `workflow/workflow.md` in the folder that `watchd root` prints tells how to get `<artifacts>`.
   Reply with the answer and the recommendation.

## POC

- Build only what the question needs. It needs no spec, no plan, no review, and no PR. Write a test
  only if it helps to answer the question.
- Build it on the work branch, never on trunk. Outside a git repo, use a scratch folder.
- Commit it as one commit directly before you save the report. Do not push it. Follow the commit
  convention of the project and put "POC" in the subject, for example `[ABC-123] POC: retry queue`.
  With no convention, use `poc: <topic>`.

## From a probe to a change

If the answer leads to code, suggest a new work. Give the user the `/work --split` command. Its task
text has the report path and the POC commit SHA, as references for the new work. Outside a git repo,
`--split` does not work: give the `/work` command with no `--split`, for the user to send after
`/clear` or in a new session.

If the user wants to continue on the same branch, the work continues as a `change` from the design
phase. Decide in the design what happens to the POC commit: keep it, change it, or revert it. Put
the decision in the summary.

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
