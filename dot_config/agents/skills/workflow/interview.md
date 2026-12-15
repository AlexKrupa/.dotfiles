# Interview rules

The rules of `refine`, `diagnose`, and `probe` for questions to the user.

- Facts are your job. Read the code, the docs, and the history, or run a command, before you ask.
  Decisions are the user's job.
- Ask about a decision if the user would notice the result later: behavior, scope, a public
  interface, a data format, or something that is costly to undo. Make the other decisions yourself.
- Ask in rounds. A round has the open questions that do not depend on each other's answers. Hard
  questions need a small round, quick ones fit in a larger round. After the answers, find the
  questions that they open.
- Give a recommendation with each question, and options if there are any.
- Show more than one approach only if they are comparable. Else, give one approach and its reason.
- Challenge the idea: name a simpler solution, a conflict with the code, or an edge case. Use a
  concrete scenario.
- Answer the questions of the user before you continue. A question is not an approval.
- Stop when no open decision changes the result. If the request already settles everything, ask
  nothing and go to the summary.

End with one summary in the chat and wait for one approval. Do not ask for an approval of each
section, or for a second approval of the saved file. The summary has the decisions that you made
for the user, so that the user can correct them.
