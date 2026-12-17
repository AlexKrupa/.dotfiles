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

1. Read the code, docs, and earlier specs that the idea touches.
2. Interview the user with the rules of `~/.config/agents/skills/workflow/interview.md`. Find out
   the purpose first, if the request does not tell it.
3. If the work is large, suggest how to divide it. The user decides.
   - Parts that build on each other: a stack of branches in this worktree.
   - A distinct part that can have its own PR and does not need the rest: a separate work. Give
     the user the `/work --split` command with its task text. Outside a git repo, `--split` does
     not work: give the `/work` command with no `--split`, for the user to send after `/clear` or
     in a new session.
4. Show the summary: goal, approach, decisions, what is out of scope, how to prove that it works,
   and the size. Wait for the approval.
5. If the size is not trivial, save the spec to
   `~/.ai/<repo-name>/specs/YYYY-MM-DD-<optional-ticket-id>-<topic>-design.md`. Read it once for
   contradictions, open points, and text with two meanings, and fix them.

## Spec

```markdown
# <Topic>

## Goal
<the problem, and the result that solves it>

## Approach
<the decisions, with a reason where it is not obvious>

## Files
<the areas or files that change>

## Tests
<the behavior to prove>

## Out of scope
<only if a reader could expect it>
```

The detail follows the work: a few lines for a small change, subsections for a large one. Write
what the conversation decided and the facts that the implementer cannot find quickly. Do not write
the implementation. Use a snippet only if it states a decision better than prose, for example a
schema, a file format, or an interface.
