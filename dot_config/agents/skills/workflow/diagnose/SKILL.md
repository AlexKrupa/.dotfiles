---
name: diagnose
description: >-
  The diagnose phase of the workflow. Finds the cause of a problem and agrees on the fix with the
  user. Use when the workflow or the user calls it.
argument-hint: "[problem]"
disable-model-invocation: true
---

# diagnose

Finds the cause of a problem. The result is a diagnosis approved by the user. Do not fix the problem
until they approve it.

1. Symptom: find the exact failure, the expected behavior, and when it started.
2. Reproduction: find one command that fails with this symptom. Make it quick and repeatable, but
   keep the effort in proportion to the problem. If reproducing it is impossible or too expensive,
   say why, and continue with the evidence you have.
3. Cause: trace the symptom back to where the error starts. Test each theory with the cheapest check
   that could disprove it, one change at a time. The cause must explain all the evidence. You can
   add temporary logs and edits, but remove them before the summary.
4. If several theories have failed and you have no new evidence, stop. Tell the user what you know
   and what you need.
5. Interview the user about any open decisions, for example the scope of the fix. Follow
   `~/.config/agents/skills/workflow/interview.md`. Often there are none.
6. Show the summary: cause, evidence, confidence, fix, regression test, how to try the fix, and
   size. Wait for approval.
7. If the size is not trivial, save the diagnosis to
   `<artifacts>/specs/YYYY-MM-DD-<optional-ticket-id>-<topic>-design.md`. If the cause is outside
   the repo and no code changes, save it to
   `<artifacts>/reports/YYYY-MM-DD-<optional-ticket-id>-<topic>.md`.
   `~/.config/agents/workflow/workflow.md` explains how to get `<artifacts>`.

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

## Try it

<how to try the fix in the real program: the steps, the expected results, and the steps that only the
user can do. Follow the rule for "Try it" steps in `~/.config/agents/skills/workflow/refine/SKILL.md`.
If the regression test is enough, say so and why.>
```

Confidence is high only if you reproduced the problem and confirmed that changing the cause makes it
appear or disappear. Replace secrets in logs and commands with `<REDACTED>`.
