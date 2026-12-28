---
name: handoff
description: >-
  Use when the user runs /handoff. Continues the same work in a fresh session with an empty context, or parks the work for later.
argument-hint: "[park] [focus] (none: refresh)"
disable-model-invocation: true
allowed-tools:
  - Bash(${CLAUDE_SKILL_DIR}/handoff.sh *)
---

# handoff

Writes a handoff document so that a fresh agent can continue the same work. To start a different
task in a new worktree, use `/work --split` instead.

Input: the skill arguments are optional free text.

- The word `park`: write the file and stop. This session stays as it is.
- Other text: the focus of the next session. Include only the context relevant to it.
- No text: the next session continues the same work.

## Steps

1. Get the file path. The topic is 2 to 5 English words about the work. If the branch name starts
   with a ticket id, pass that id:

   ```sh
   <skill folder>/handoff.sh path '<topic>' [<ticket-id>]
   ```

2. Write the handoff document to that path:
   - Summarize this session for the fresh agent.
   - Include a "Suggested skills" section with the skills that the next agent must load.
   - Do not copy content that is already in other artifacts (specs, plans, ADRs, issues, commits,
     diffs). Refer to them by path or URL.
   - If the work deviated from a spec or plan, state the difference and the reason, for example "The
     plan says Room. This session uses DataStore, because the data is one small object." Do not edit
     the spec or plan for this.
   - If only a status in an artifact is out of date, for example a finished plan step that is not
     checked off, update the artifact.
   - Keep the user's instructions to ignore something, for example "ignore the lint warning in
     `:settings`". Otherwise, the next agent might try to fix it.
   - Redact sensitive data, for example API keys, passwords, or personal data.

3. Park: end the turn. The last line of the reply is `` 📄 Handoff: `<path>` ``.

4. Otherwise, refresh:

   ```sh
   <skill folder>/handoff.sh refresh <path>
   ```

   In a `nono` sandbox (`printenv NONO_CAP_FILE` prints a path), run it as a background task.

5. Report the result, then end the turn. Do not call more tools.
   - Exit `0`: "This session clears after this turn and continues from the file. Do not type in this
     pane until the prompt shows." If clearing the session or sending the prompt fails, kamaji sends
     a notification with the error and the path of the prompt file. The last line of the reply is
     `` 📄 Handoff: `<path>` ``.
   - Exit `4` (not in a multiplexer): tell the user to clear the session, then send the line that
     the script printed.
   - Exit `1`: the stderr text, verbatim.
