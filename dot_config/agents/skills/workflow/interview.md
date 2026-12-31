# Interview rules

How `refine`, `diagnose`, and `probe` get decisions from the user.

- Finding facts is your job, and making decisions is the user's. Before you ask, read the code, the
  docs, and the history, or run a command. Do this yourself instead of using a subagent, so that the
  facts stay in this conversation.
- Raise a decision if the user could notice its effect later. Examples: behavior, scope, a public
  interface, a data format, or something that is costly to undo. Make the other decisions yourself.
- Leave out decisions that keep the current behavior.
- Present the decisions in rounds. A round is one message with decision statements, laid out as in
  "Decision statements" below.
  - Include every open decision that does not depend on another open one. Leave dependent decisions
    for a later round. A hard decision can have a round to itself. After each reply, check whether
    it raises new decisions.
  - Each statement says what you will do and gives a short reason. Pick a default for every
    decision, including matters of taste.
  - List only alternatives that are realistic compared to the statement.
  - Put the big decisions first, followed by the ones that build on them.
- Interpret the user's reply like this:
  - Every decision up to the last number in the reply is accepted, unless the reply changes it.
  - A number with a letter, for example `3B`, replaces decision 3 with its alternative B.
  - Free text after a number changes that decision accordingly.
  - Decisions after the last number have not been read yet. Bring them back in the next round.
  - `ok` accepts all open decisions of the round. `rest ok` accepts every open decision that the
    reply does not mention.
  - Examples for a round with decisions 1 to 6: `3B` accepts 1 and 2, replaces 3, and brings back 4
    to 6. `3B 5A` accepts 1, 2, and 4, replaces 3 and 5, and brings back 6. `3B, rest ok` accepts
    all except 3, which it replaces.
- Start your next message with one line that says how you understood the reply: which decisions are
  accepted, replaced, or still open.
- When you bring a decision back, update it to match the alternatives the user has picked.
- Pin down the terms. If the user uses a vague term, or one that can mean several things in the
  code, ask what they mean. If the repo has a `GLOSSARY.md`, check the terms against it, but do not
  edit it during the interview.
- Check what the user says about the code against the code itself. If the two disagree, point it out
  and ask which is correct.
- Challenge the idea: point out simpler solutions and conflicts with the code. Come up with concrete
  edge cases that test each decision, for example "two syncs start at the same time".
- Answer the user's questions before you continue. A question is not an approval.
- Stop when every decision is settled and there are no unstated assumptions. If the request already
  settles everything, skip the rounds and go to the summary.

## Decision statements

- A numbered line with the statement in bold: what you will do.
- Below it, a blockquote with the reason on the first line and one alternative on each next line.
  End each line except the last with a `\` hard break. No "Why:" label.
- Alternatives get letters in a fixed order: `3A`, `3B`, `3C`. The statement is your recommendation,
  so do not mark any alternative as recommended.
- Example:

  ```markdown
  1. **The cache stores responses in `~/.cache/foo/`, one file for each URL.**

  > This follows the XDG spec and survives a reboot.\
  > 1A: one SQLite file.\
  > 1B: memory only, cleared when the process ends.
  ```

## Continue or split

If the next step could be a separate work, propose where to do it, as a decision statement. Do not
give the user a command to copy.

- Pick "continue" if the step is small or needs the context of this session. Pick "split" if it is
  separate and the report or spec is enough to start from.
- Start the statement with "I continue this work here" or "I split `<the part>` into a new work".
  The other choice is the alternative.
- For the split of one design into child works, write one statement with all parts and their order.
  Parts that have nothing to do with each other are independent works, not child works: write one
  statement for each.
- Examples:

  ```markdown
  1. **I continue this work here: fix the SIGTERM test.**

  > The fix is small and uses what this session found.\
  > 1A: split it into a new work, with its own worktree and agent.

  2. **I split the GitHub support into a new work, with its own worktree and agent.**

  > It is large and needs its own design. The report has all the context.\
  > 2A: continue this work here.
  ```

- If the user accepts or picks a split, call the `work` skill. If the user accepts or picks
  "continue", do the step in this session, without calling a skill.
- If the user asks a question, that is not a decision. Answer it, then show the statement again.
- You cannot split outside a git repo. Offer a new session instead: give the user the `/work`
  command to send after `/clear`.

## Summary

End with one summary in the chat. Include the decisions you made on the user's behalf, so that they
can correct them. List the terms you defined, and say which ones are new to `GLOSSARY.md`. Finish by
asking the user to confirm that you understood each other correctly. This confirmation is the
approval. Do not ask them to approve each section, or to approve the saved file again.
