---
name: refine
description: >-
  The design phase of the workflow. Refines an idea with the user, then writes the spec. Use when
  the workflow or the user calls it.
argument-hint: "[idea]"
disable-model-invocation: true
---

# refine

Turns an idea into a design that the user approves, and then into a spec.

If the first prompt is a direct change request without unknowns or decisions, the size is trivial:
skip step 2. If you need to ask questions to find out that a request is small, do the full
interview.

1. Read the code, docs, and earlier specs that the idea touches.
2. Interview the user as described in `~/.config/agents/skills/workflow/interview.md`. If the
   request does not state its purpose, ask about that first.
3. If the work is large, suggest how to divide it. The user decides.
   - Parts that build on each other: a stack of branches in this worktree.
   - A separate part that can have its own PR and does not need the rest: a new work. Propose it as
     described in "Continue or split" in `~/.config/agents/skills/workflow/interview.md`.
4. Show the summary: goal, approach, decisions, terms, the public APIs that the change adds or
   changes, the tests (what they prove and at which level), what is out of scope, and the size. Ask
   about the test level only if it is not obvious. Wait for confirmation.
5. If the size is not trivial, save the spec to
   `<artifacts>/specs/YYYY-MM-DD-<optional-ticket-id>-<topic>-design.md`.
   `~/.config/agents/workflow/workflow.md` explains how to get `<artifacts>`. List the decisions
   from the conversation and check that each one is in the spec. Read the spec once to look for
   contradictions, open points, and ambiguous text, and fix what you find.

## Spec

```markdown
# <Topic>

## Goal

<the problem, and the result that solves it>

## Behavior

<scenarios: a situation, then the expected result, with the edge cases>

## Decisions

<each decision, its reason, and the options that the user rejected>

## Public APIs

<only if the change adds or changes them: signatures, commands, data formats, schemas>

## Terms

<only if the interview gave terms an exact meaning>

## Tests

<the behaviors to prove, and the level of each test: a public API by default, or an internal unit
with complex logic, for example an algorithm>

## Files

<the areas or files that change>

## Out of scope

<only if a reader could expect it>
```

- The spec is a summary of the conversation, not a transcript, but it includes every decision.
- To check the spec, ask whether someone who has not seen the conversation would build the same
  thing from it.
- Use snippets for public APIs, data formats, and schemas. Do not write step-by-step implementation
  instructions.
- Match the level of detail to the work: a few lines per section for a small change, subsections for
  a large one.
