---
name: draft-ticket
description:
  Writes one ticket draft (task, bug, or spike) as a Markdown file under ~/.ai/<repo>/tickets/,
  for any issue tracker. Run only when the user calls /draft-ticket or when the instructions of
  another skill tell you to run draft-ticket. Do not run it for other requests about tickets,
  issues, or bug reports.
argument-hint: "<topic>"
allowed-tools:
  - Bash(~/.config/agents/skills/draft-ticket/ticket-path.sh *)
  - Bash(~/.config/agents/skills/draft-ticket/ticket-id-rename.sh *)
  - Bash(kamaji ticket *)
---

# draft-ticket

Writes one ticket draft as a Markdown file. A person or another skill can then copy it, translate
it, or publish it to an issue tracker. This skill does not know which tracker is used and does not
publish. Once the ticket is published, the caller can pass the real ticket id, and this skill
replaces the placeholder id with it (see "Real ticket id").

## Output rules

- Write in English, even when the prompt or the sources use a different language. Keep the text easy
  to translate.
- Describe work that still has to be done, for the person who will do it. If the source is finished
  work (a branch, a plan, a conversation after the implementation), describe the problem and the
  required result, not the existing code. Do not say that something is done, added, or implemented.
- Do not mention the sources: no "as discussed", "from the brainstorm", "on this branch", and no
  links to local files.
- Keep the ticket high level. Do not mention classes, functions, files, libraries, or the code
  structure. Describe a chosen approach only if it affects the result: behavior, UX, API contract,
  data format, or scope.
- If the user asks for implementation details, put them only in "Implementation notes".
- Write only what the sources and the user say. Do not add your own requirements, edge cases,
  checks, questions, numbers, or impact. If the source is short, the ticket is short.
- Keep the ticket short. Context: 1-2 sentences. Requirements: at most 5 short items. Leave out
  things the implementer would do anyway, for example doc updates or tests, and keep the
  requirements that are not obvious. If more than 5 remain, propose a split (workflow step 3).
- Write each fact once, in one section.
- Leave out optional sections that would be empty. Do not write "None" or "N/A".
- Make the ticket easy to scan: short paragraphs of 1-3 sentences, and lists for items.
- Prose in the file can be wrapped. Before publishing the text as a description or a comment, not as
  an `.md` file, join the wrapped lines with
  `prettier --no-config --prose-wrap never --parser markdown < <file>`. It prints the text, and
  the draft file stays wrapped. Without it, some trackers show each line break as a new line.

## Ticket format

Frontmatter with only `type` (`task`, `bug`, or `spike`), then the H1 title, then the `##` sections
of the type, in the order below.

```markdown
---
type: task
---

# Add CSV export of all notes

## Context
```

Title:

- Task: imperative, for example "Add CSV export of all notes".
- Bug: the symptom, for example "App closes when the user rotates the note editor".
- Spike: a question or a topic, for example "Compare options for note sync between devices".
- No type prefix. Approximately 80 characters or less.

Sections that more than one type uses:

- **Out of scope** - work that this ticket does not include, and rejected alternatives, with the
  reason if the sources give one.
- **Open questions** - points that the user or the sources have not settled.
- **References** - links to issues, documents, designs, and web pages.

### Task

1. Context - why the change is needed: the problem, what prompted the ticket, and the expected
   improvement.
2. Requirements - a list of the required results. Each item is a pass/fail check that the user or a
   tester can observe, for example "Settings > Data has an option that starts the export". The list
   also serves as the acceptance criteria, so do not write a separate section for them.
3. Out of scope (optional)
4. Implementation notes (only when the user asks)
5. Open questions (optional)
6. References (optional)

### Bug

1. Environment - the values that apply, for example device, OS version, app version, frequency
   (always, sometimes, once), and last working version. Write "Unknown" for an unknown value.
2. Steps to reproduce - a numbered list.
3. Actual behavior
4. Expected behavior
5. Impact (optional) - only if it comes from data or from the user. Do not estimate it.
6. Logs and screenshots (optional)
7. Workaround (optional)
8. Open questions (optional)
9. References (optional)

### Spike

1. Context
2. Questions to answer
3. Expected output - the deliverable (for example a document, a decision, or a prototype) and what
   it must contain.
4. Acceptance criteria - pass/fail checks for the deliverable, for example "Compares all 3 options".
   Base each check on a question or a fact from the sources.
5. Out of scope (optional)
6. Open questions (optional)
7. References (optional)

## Who writes the draft

- If the session is also used for other work, for example a design or an implementation, let a
  subagent write the draft. This keeps the draft text out of the conversation.
- If the ticket is the first task of the session, or if you cannot start subagents, write the draft
  yourself.

If you use a subagent, do steps 1 to 4 of the workflow yourself first. Then:

1. Write a brief for the subagent. It has not seen the conversation, so include everything the
   ticket needs: the type, the facts, the decisions, the rejected alternatives, the open questions,
   and the links. Do not write the ticket text in the brief.
2. Start one subagent with the brief, the path of this file, and this task: "Follow the output rules
   and the ticket format of this file. Do step 5 of the workflow. Do not do research, ask questions,
   or start subagents. Reply with only the title, the path, and any facts missing from the brief."
   If the harness lets you choose the model, use a lighter one than in this session, because the
   brief has all the facts and the subagent only has to write.
3. Reply with the title, the open questions, and the path line of step 6. Do not show the file.
4. For corrections, continue the same subagent. If the harness does not support that, start a new
   one with the file path and the correction. If the user edited the file, keep their text.

## Workflow

1. Work out the type from the prompt and the conversation. State it in one line, for example "Type:
   bug". Ask only if it is not clear.
2. Collect the context. Do the research yourself, without subagents. If the session already has the
   context, do not research it again. A few reads are enough, unless the user asks for deep
   research.
   - Always: the prompt and the current conversation.
   - Plans, specs, the branch diff, or commits: only if the user refers to them, for example "this
     branch" or a file path.
   - The codebase and linked URLs or issues: if they help to describe the problem or the current
     behavior.
3. If parts of the scope could be delivered separately, tell the user and propose a split. Then
   write one ticket for the part they pick.
4. If the sources do not cover a required section, ask the user in the reply text.
   - Put independent questions in one numbered list. Recommend an answer if you have one.
   - If a question depends on the answer to another one, wait for that answer first.
   - If the user does not know the answer, add the point to "Open questions". For a bug environment
     value, write "Unknown".
   - If all required sections are covered, do not ask. Write the file.
5. Get the path and write the file there:

   ```sh
   path="$(~/.config/agents/skills/draft-ticket/ticket-path.sh "<title>")"
   ```

6. Show the full content of the file, unless a subagent wrote it. The last line of the reply is
   `` 📄 Ticket draft: `<path>` ``. If the user asks for changes, edit the same file. Every reply
   that changes the file ends with the `📄 Ticket draft:` line.

## Real ticket id

Do these steps when the caller passes the real id of the ticket you wrote. Do not ask before you
start.

If the current branch is the trunk, or the ticket is not about the work on the current branch, stop
here, because no work has started on the ticket yet. Otherwise, link the ticket to the work on the
branch. Put the id and the title in single quotes, with each `'` in the title replaced by a space:

```sh
kamaji ticket '<ticket-id>' --title '<title>'
```

`kamaji config get ticket.placeholder` prints the repo's placeholder id, for example `ABC-0`. If
there is none, or the name of the current branch does not contain it, stop here and keep the branch
name. An example of a branch with the placeholder is `ABC-0/csv-export`.

Otherwise, put the real id in the branch and its commits:

1. Select the branches. Always include the current branch. Also include a branch below it in the
   git-spice stack (`git-spice log short --json`) if its name has the placeholder id and its commits
   were a source for the ticket.
2. Run the script. It renames the branches, puts the id in the commit messages and in the lines that
   the branches added, and renames the multiplexer workspace and the agent session. Put the ticket
   title in single quotes, with each `'` replaced by a space.

   ```sh
   ~/.config/agents/skills/draft-ticket/ticket-id-rename.sh <placeholder> <ticket-id> <branch>... --title '<title>'
   ```

3. Exit `2`: the branches have already been pushed. Each `pushed:` line shows a branch and its
   upstream, and the MR URL if git-spice knows it. Check for an open MR there, or with the forge
   tool from the project instructions.
   - If a branch has an open MR, do not rename anything, because the MR would stay on the old remote
     branch. The branches and commits keep the placeholder id. Tell the user to put the real id in
     the title or the description of the MR, and stop.
   - If no branch has an open MR, run the same command again with `--push`.
   - If you cannot find out, ask the user.
4. Exit `1` or `3`: show the stderr text to the user, verbatim, and stop.
5. Rename each file in `~/.ai/<repo>/{specs,plans,reviews}` that this session read or wrote and that
   has the placeholder id in its name. Replace the placeholder id with the real id.
6. Show the output lines of the script and the renamed files. If a line starts with
   `session: manual rename`, tell the user to rename the session to the title in that line.
