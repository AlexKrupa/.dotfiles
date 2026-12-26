# Interview rules

The rules of `refine`, `diagnose`, and `probe` for the decisions of the user.

- Facts are your job. Read the code, the docs, and the history, or run a command, before you ask.
  Look them up yourself, not with a subagent, so that the facts stay in this conversation. Decisions
  are the user's job.
- If the user can notice the result of a decision later, raise the decision. Examples: behavior,
  scope, a public interface, a data format, or something that is costly to undo. Make the other
  decisions yourself.
- Leave out decisions that keep the current behavior.
- Present the decisions in rounds. A round is one message with decision statements, in the layout of
  "Decision statements" below.
  - A round has each open decision whose prerequisites are settled. A decision that depends on an
    open decision waits for a later round. A hard decision can have a round of its own: then the
    other decisions wait. After the replies, find the decisions that they open.
  - Each statement says what you will do and gives a short reason. Pick a default for each decision,
    also for a decision that is a matter of the user's taste.
  - Add only the alternatives that are comparable with the statement.
  - Put the large decisions first, and the decisions that build on them after them.
- Read the user's reply with these rules:
  - Each decision before the last number in the reply is accepted, unless the reply changes it.
  - A number with a letter, for example `3B`, replaces decision 3 with its alternative B.
  - Free text on a number changes that decision as the text says.
  - Each decision after the last number in the reply is unread. It comes back in the next round.
  - `ok` accepts all open decisions of the round. `rest ok` accepts all open decisions that the
    reply does not mention.
  - Examples for a round with decisions 1 to 6: `3B` accepts 1 and 2, replaces 3, and brings back 4
    to 6. `3B 5A` accepts 1, 2, and 4, replaces 3 and 5, and brings back 6. `3B, rest ok` accepts
    all except 3, which it replaces.
- After each reply, start your message with one line that says how you read the reply: which
  decisions are accepted, replaced, or still open.
- A decision that comes back in a later round is updated for the alternatives that the user picked.
- Make terms exact. If the user uses a vague term, or a term that can mean more than one thing in
  the code, ask which meaning. If the repo has `GLOSSARY.md`, compare the terms with it. Do not edit
  it during the interview.
- Check what the user says about the code against the code. If they do not agree, name the
  contradiction and ask which one is correct.
- Challenge the idea: name a simpler solution or a conflict with the code. Make up concrete edge
  cases that test the limits of each decision, for example "two syncs start at the same time".
- Answer the user's questions before you continue. A question is not an approval.
- Stop when every decision is settled and nothing is assumed silently. If the request already
  settles everything, present no round and go to the summary.

## Decision statements

- A numbered line with the statement in bold: what you will do.
- Below it, a blockquote with the reason on the first line and one alternative on each next line.
  End each line except the last with a `\` hard break. No "Why:" label.
- Alternatives get letters in a fixed order: `3A`, `3B`, `3C`. The statement is the pick, and no
  alternative is recommended.
- Example:

  ```markdown
  1. **The cache stores responses in `~/.cache/foo/`, one file for each URL.**

  > This follows the XDG spec and survives a reboot.\
  > 1A: one SQLite file.\
  > 1B: memory only, cleared when the process ends.
  ```

## Continue or split

When a next step can be a new work, propose where to do it, as a decision statement. Do not give the
user a command to copy.

- Pick "continue" if the step is small or needs the context of this session. Pick "split" if it is
  separate and the report or the spec is enough to start it.
- Start the statement with "I continue this work here" or "I split `<the part>` into a new work".
  The other choice is the alternative.
- With several parts, write one statement for each part.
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
  "continue", do the step in this session, with no skill call.
- A question of the user is not an answer. Answer it, then show the statement again.
- Outside a git repo, a split is not possible. The alternative is a new session: give the `/work`
  command, for the user to send after `/clear`.

## Summary

End with one summary in the chat. The summary has the decisions that you made for the user, so that
they can correct them. It lists each term that got an exact meaning, and says which terms are new to
`GLOSSARY.md`. It ends with a request to confirm that you and the user have the same understanding.
This confirmation is the approval. Do not ask for an approval of each section, or for a second
approval of the saved file.
