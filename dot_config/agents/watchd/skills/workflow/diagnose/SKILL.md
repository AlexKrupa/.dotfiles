---
name: diagnose
description: >-
  The diagnose phase of the workflow. Finds the cause of a problem and agrees on the fix with the
  user. Use when the workflow or the user calls it.
argument-hint: "[problem]"
disable-model-invocation: true
---

# diagnose

Finds the cause of a problem. The result is a diagnosis that the user approved. Do not fix the
problem before the approval.

1. Symptom: find the exact failure, the expected behavior, and when it started.
2. Reproduce it: find one command that fails with this symptom. Make it quick and repeatable, in
   proportion to the problem. If a reproduction is not possible or too expensive, say why, and
   continue with the evidence that you have.
3. Cause: follow the evidence from the symptom back to the place where the error starts. Test each
   theory with the cheapest observation that can disprove it, one change at a time. The cause must
   explain all the evidence. Temporary logs and edits are permitted. Remove them before the summary.
4. If several theories fail and you have no new evidence, stop. Tell the user what you know and what
   you need.
5. Interview the user about open decisions, for example the scope of the fix. Use the rules of
   `skills/workflow/interview.md` in the folder that `watchd root` prints. Often there are none.
6. Show the summary: cause, evidence, confidence, fix, regression test, and size. Wait for the
   approval.
7. If the size is not trivial, save the diagnosis to
   `<artifacts>/specs/YYYY-MM-DD-<optional-ticket-id>-<topic>-design.md`. If the cause is outside
   the repo and no code changes, save it to
   `<artifacts>/reports/YYYY-MM-DD-<optional-ticket-id>-<topic>.md`. `workflow/workflow.md` in the
   folder that `watchd root` prints tells how to get `<artifacts>`.

## Diagnosis

```markdown
# <Problem>

## Cause

<the cause, and how it leads to the symptom>

## Evidence

<the reproduction command and its result, or the evidence without a reproduction>

**Confidence:** <high, medium, or low> - <reason>

## Fix

<the change, and other places with the same cause>

## Regression test

<the behavior that the test proves, or why no test is possible>
```

The confidence is high only if you reproduced the problem and saw that the cause controls it.
Replace secrets in logs and commands with `<REDACTED>`.
