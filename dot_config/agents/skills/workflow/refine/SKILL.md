---
name: refine
description: >-
  The design phase of the workflow. Refines an idea with the user, then writes the spec. Use when
  the workflow or the user calls it.
argument-hint: "[idea]"
disable-model-invocation: true
---

# refine

Turns an idea into a design that the user approved, and the design into a spec.

If the first prompt is a direct change request with no unknowns and no decisions, skip step 2.
The size is trivial. A request that is small only after questions gets the full interview.

1. Read the code, docs, and earlier specs that the idea touches.
2. Interview the user with the rules of `~/.config/agents/skills/workflow/interview.md`. Find out
   the purpose first, if the request does not tell it.
3. If the work is large, suggest how to divide it. The user decides.
   - Parts that build on each other: a stack of branches in this worktree.
   - A distinct part that can have its own PR and does not need the rest: a separate work. Give
     the user the `/work --split` command with its task text. Outside a git repo, `--split` does
     not work: give the `/work` command with no `--split`, for the user to send after `/clear` or
     in a new session.
4. Show the summary: goal, approach, decisions, terms, the public APIs that the tests go through,
   what is out of scope, how to prove that it works, and the size. Ask about the public APIs only if the
   choice is not obvious. Wait for the confirmation.
5. If the size is not trivial, save the spec to
   `~/.ai/<repo-name>/specs/YYYY-MM-DD-<optional-ticket-id>-<topic>-design.md`. List the decisions
   of the conversation and find each one in the spec. Read the spec once for contradictions, open
   points, and text with two meanings. Fix what you find.

## Spec

```markdown
# <Topic>

## Goal
<the problem, and the result that solves it>

## Behavior
<scenarios: a situation, then the expected result, with the edge cases>

## Decisions
<each decision, its reason, and the options that the user rejected>

## Interfaces
<only if the change has them: public APIs, data formats, schemas>

## Terms
<only if the interview gave terms an exact meaning>

## Tests
<the public APIs that the tests go through, and the behaviors to prove>

## Files
<the areas or files that change>

## Out of scope
<only if a reader could expect it>
```

- The spec is a summary of the conversation, not a transcript. It drops no decision.
- Test: an implementer who did not see the conversation builds the same thing from the spec.
- Use snippets for interfaces, data formats, and schemas. Write no step-by-step implementation.
- The detail follows the work: a few lines for each section of a small change, subsections for a
  large one.
