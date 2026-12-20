# Interview rules

The rules of `refine`, `diagnose`, and `probe` for questions to the user.

- Facts are your job. Read the code, the docs, and the history, or run a command, before you ask.
  Look them up yourself, not with a subagent, so that the facts stay in this conversation.
  Decisions are the user's job.
- Ask about a decision if the user would notice the result later: behavior, scope, a public
  interface, a data format, or something that is costly to undo. Make the other decisions yourself.
- Ask in rounds. A round has each open decision whose prerequisites are settled. A question that
  depends on an unanswered question waits for a later round. A hard question can have a round of
  its own: then the other questions wait. After the answers, find the questions that they open.
- Give a recommendation with each question, and options if there are any.
- Show more than one approach only if they are comparable. Else, give one approach and its reason.
- Make terms exact. If the user uses a vague term, or a term that can mean more than one thing in
  the code, ask which meaning. If the repo has `GLOSSARY.md`, compare the terms with it. Do not
  edit it during the interview.
- Check what the user says about the code against the code. If they do not agree, name the
  contradiction and ask which one is correct.
- Challenge the idea: name a simpler solution or a conflict with the code. Make up concrete edge
  cases that test the limits of each decision, for example "two syncs start at the same time".
- Answer the user's questions before you continue. A question is not an approval.
- Stop when every decision is settled and nothing is assumed silently. If the request already
  settles everything, ask nothing and go to the summary.

End with one summary in the chat. The summary has the decisions that you made for the user, so that
they can correct them. It lists each term that got an exact meaning, and says which terms are new
to `GLOSSARY.md`. It ends with a request to confirm that you and the user have the same
understanding. This confirmation is the approval. Do not ask for an approval of each section, or for
a second approval of the saved file.
