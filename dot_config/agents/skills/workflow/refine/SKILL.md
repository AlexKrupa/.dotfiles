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
   - If the summary of a split names a shared spec, read it first. Its decisions are settled: do not
     ask the user about them again.
   - Check for overlap with other works, as described under "Overlap" in
     `~/.config/agents/workflow/workflow.md`.
2. Interview the user as described in `~/.config/agents/skills/workflow/interview.md`. If the
   request does not state its purpose, ask about that first.
3. If the work is large, suggest how to divide it. The user decides.
   - Parts that build on each other: a stack of branches in this worktree.
   - Parts that have nothing to do with each other: independent works, not child works, each with its
     own spec.
   - A part of this design becomes a child work, with its own agent, if one of these is true. The
     first is the main reason:
     - It still needs input or decisions from the user.
     - It waits for a long time, for example for a PR review, while the rest goes on.
     - The whole is too big for one session to keep track of.
   - All other parts stay in this work, and subagents implement them. If it is not clear, choose
     this.
   - If several parts need the same thing, make it a part that goes first.
   - Propose the full split once, with the parts and their order, as described in "Continue or
     split" in `~/.config/agents/skills/workflow/interview.md`.
4. Show the summary: goal, approach, decisions, terms, the public APIs that the change adds or
   changes, the tests (what they prove and at which level), how to try the result (see "Try it"
   under "Spec"), what is out of scope, and the size. Ask about the test level only if it is not
   obvious. Wait for confirmation.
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

## Target

<only if the way to the result is unknown: the check, and the maximum number of attempts. The check
is a command, or if no command can show the result, criteria that a new subagent judges>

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

## Try it

<how to try the result in the real program: the steps, the expected results, and the steps that only
the user can do. If the tests are enough, say so and why.>

## Files

<the areas or files that change>

## Child works

<only for a split: each part, what it waits for, the decisions that affect more than one part, and
the cases that need several parts>

## Out of scope

<only if a reader could expect it>
```

- The spec is a summary of the conversation, not a transcript, but it includes every decision.
- To check the spec, ask whether someone who has not seen the conversation would build the same
  thing from it.
- Use snippets for public APIs, data formats, and schemas. Do not write step-by-step implementation
  instructions.
- "Try it" steps are for an agent: exact commands or actions, for example the flow to go through on
  an emulator. Give the user only what an agent cannot do, for example a login or a check on a real
  device. If a step starts test agents, use a scratch repo and say how many agents.
- With child works, this is the shared spec. Leave the details of a part to the spec of its work.
- Match the level of detail to the work: a few lines per section for a small change, subsections for
  a large one.
