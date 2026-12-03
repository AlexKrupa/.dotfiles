# deslop - git modes

Use this file in all modes except reply mode. `SKILL.md` has the rule files and the modes.

## Scope

The base is the point that tells which comments the target added (see the comment pass). The
working-tree modes are uncommitted, staged, the two branch- modes, and target.

The diff modes (branch, uncommitted, staged, and the branch- modes) include:

- Markdown and other docs that the diff changed
- Comments and docstrings that the diff changed
- Commit subjects and bodies in `<parent>..HEAD` - branch mode only

**Out of scope:** code, identifiers, string literals, tests, generated files, vendored files, PR
descriptions, and MR descriptions. Also all files outside the mode's target.

If the user's words name text, that text is in scope, also if it is in the out-of-scope list. In a
string literal, edit only the text between the quotes. Do not change the code around it. This
edit obeys the prose-only rule of the loops.

## Judgment call

Apply each fix that keeps all the facts. Ask first only if the fix removes a fact.

Test: does the reader lose data that the adjacent code or doc does not show?

| Apply immediately                                     | Ask first                              |
| ----------------------------------------------------- | -------------------------------------- |
| Banned words, filler transitions, marketing diction   | Deletion of a paragraph or a section   |
| Em-dashes, smart quotes                               | Removal of a caveat or a version note  |
| Same content, shorter sentence                        | Removal of the only example of a thing |
| Reflow to 100 chars, heading case, list structure     | Merge or deletion of a full doc        |

Keep Markdown links in files. The plain-URL rule is for replies only. Do not touch links.

Ask with **one** grouped prompt at the end. Put one item in it for each finding. Do not use one
prompt per finding.

When you update prose, replace the obsolete text with accurate text. Do not keep the obsolete text
and add a correction. The final document must read as if it was correct from the start.

Comments do not use this table. The comment pass applies to them. That pass never asks.

## Comments: delete first, then justify

If you examine a comment in place, you will defend it. Delete the comment first. Then restore it
only if it passes the test below. Do the two passes in this sequence. Never merge them.

An added comment does not exist at the base of the mode (see "Modes" in `SKILL.md`). An old comment exists at the
base.

**Pass 1 - delete all of them.** In the target, delete each added comment and docstring. Delete all
of them. Use no judgment. Make no exceptions. Do not read them first. Do not change the code lines.
Stage nothing. The deletions stay in the working tree. Pass 2 reads them there.

Pass 1 does not delete old comments:

- If the diff changed an old comment, pass 2 examines only the changed lines, with the same
  questions. Delete each changed line that fails question 1. Keep the unchanged lines.
- In target mode, pass 2 also examines each old comment in the target that the diff did not
  change. In file mode, pass 2 examines all comments in the target. Ask the same questions about
  the full comment where it is, with no deletion first. If it fails question 1, delete it. If it
  passes question 1 and obeys the rule files, do not change it.

**Pass 2 - one comment at a time.** Show each deleted comment with the adjacent code. In branch and
path mode, run `git diff -U8 -- <file>...`. In the working-tree modes, run
`git diff --no-index -U8 <copy> <file>` for each file, with the copies from step 3 of the
working-tree loop. Process them in diff order, one comment per step. For each comment, answer
these questions in sequence. Stop at the first question that gives a decision.

1. **Is it redundant?** Does it look unrelated to the code at that location? Can a reader infer it
   from that code? If the answer to one of these questions is yes, the comment **stays deleted**.
   This is the default result.
2. **Does it fit in one simple sentence?** If the comment is already one simple sentence that
   obeys the rule files, restore it unchanged. If it fits in one sentence but is longer, write that
   sentence. Write the point again in one line. Do not write the original with fewer words.
3. **If not:** cut the comment, then write it again as the rule files tell. Give the why, not the
   what. Include no history, no filler, and no banned words.

Never run question 2 or question 3 on a comment that failed question 1.

Restore or write a comment with a file edit. Never use git to restore it.

A comment passes question 1 only for data that the code cannot show:

- a why
- a constraint that is not visible at this line
- a workaround with its cause
- a contract that callers use
- a link to an issue or a spec

"It explains what the function does" is not a sufficient reason. The function shows that.

Docstrings that the repo makes necessary (public API, a doc linter) do not use question 1. Start
them at question 2 and reduce them to one line.

Expected result: you delete most comments. Almost all kept comments are one sentence. If you kept
most comments, pass 2 defended them instead of judging them. Do pass 2 again.

Never prompt the user about a comment. Deletion is the default. The user sees each deletion in the
diff of the backup ref against the branch, or in `git diff` in the working-tree modes.

## Branch and path loop

0. **Precondition:** `git status --porcelain` must give no output. If it gives output, show the
   dirty paths to the user. Tell the user to commit or stash. Do not stash automatically.
1. Read the rule files and this file (see `SKILL.md`).
2. Find the base. Also do this step with path args - step 7 needs `<parent>`. Path args change
   only the targets. If the arguments have `parent <ref>`, `<parent>` is `<ref>`. Skip the script.
   Else run:

   ```
   ~/.config/agents/bin/git-diff-context.sh --parent-only
   ```

   Use its `parent:` value as `<parent>`. Do not calculate it again.

3. Collect the targets. Use `git diff --name-only <parent>...HEAD`, filtered to the files that hold
   prose. Use `git log --format='%H %s%n%b' <parent>..HEAD` for the messages.
4. Edit the prose in place. Edit prose only. If you change one code line, you went too far.
5. Run the comment pass on the code files in scope. Delete all touched comments, then justify each
   comment again. Do both passes, in sequence.
6. For each message that needs a rewrite, write the full new message (subject, empty line, body) to
   a temp file. Then run:

   ```
   <skill folder>/git-reword-fixup.sh <parent> <sha> <message-file>
   ```

   The script builds the `amend!` commit. It stops on an out-of-range sha, a duplicate subject, or a
   dirty index. Do not write `amend!` commits manually.

7. Fold the file edits into their commits. Give only the files that you edited in this pass:

   ```
   ~/.config/agents/bin/git-absorb-fixes.sh <parent> <file>...
   ```

   Process its `needs-message` files as `review-me` does. Write one conventional-commit line for
   each file. Then run `git commit -m "<msg>" -- <file>`.

8. If the repo lints prose, run the linter on the touched files. Examples: markdownlint, vale, a
   formatter with a comment width. If the repo has no linter, tell the user. Do not invent a
   command.
9. If steps 6 and 7 made commits, squash them. Do not ask first:

   ```
   ~/.config/agents/bin/git-squash-fixups.sh <parent>
   ```

   If it exits non-zero, show its error and the backup ref. Do not resolve a conflict.

## Working-tree loop

Use this loop in the uncommitted, staged, branch-uncommitted, branch-staged, and target modes. The
tree can be dirty. The user's changes stay where they are, in the working tree or in the index.

1. Read the rule files and this file (see `SKILL.md`).
2. Get the scope:

   | Mode               | Command                                                            |
   | ------------------ | ------------------------------------------------------------------ |
   | uncommitted        | `~/.config/agents/bin/git-diff-context.sh --uncommitted`               |
   | staged             | `~/.config/agents/bin/git-diff-context.sh --staged`                    |
   | branch-uncommitted | `~/.config/agents/bin/git-diff-context.sh --uncommitted --with-branch` |
   | branch-staged      | `~/.config/agents/bin/git-diff-context.sh --staged --with-branch`      |
   | target             | `~/.config/agents/bin/git-diff-context.sh`                             |

   Use its `parent:` value as the base and its `diff-command` for the diff. In the uncommitted
   modes, each `??` line in `## Uncommitted` is an untracked file. All of its comments are added.
   In target mode, if the helper stops because the branch has no diff, use `HEAD` as the base.

3. Collect the targets. In the diff modes, use the `diff-command` with `--name-only`, plus the
   untracked files, filtered to the files that hold prose. In target mode, find the text that the
   user's words name. If the words match no text, or more text than the user can mean, ask before
   you edit. Then copy each target file to a temp dir. Pass 2 of the comment pass diffs against
   these copies.
4. Edit the prose in place. Edit prose only. If you change one code line, you went too far.
5. Run the comment pass on the code files in scope. In target mode, `git diff <base> -- <file>`
   shows the added comments. An untracked file has only added comments.
6. If the repo lints prose, run the linter on the touched files, as in step 8 of the branch and
   path loop.

## File loop

Use this loop in file mode. Use no git command and no helper script.

1. Read the rule files and this file (see `SKILL.md`).
2. Collect the targets: the files at the path args, or the text that the user's words name. A
   directory arg includes the files in it that hold prose. If the words match no text, or more
   text than the user can mean, ask before you edit.
3. Edit the prose in place. Edit prose only. If you change one code line, you went too far.
4. Run the comment pass on the code files in scope. All comments are old.
5. If the files are in a project that lints prose, run the linter on the touched files, as in step
   8 of the branch and path loop.

## Summary (git modes)

Print only these lines, in this sequence. Skip the lines that do not apply to the mode. Then print
the grouped prompt, if there are deferred items. Do not add an intro line, quoted comments, or
other lists. The fixups or `git diff` show each edit.

- Files changed: count and one line for each
- Comments: N deleted, N kept as one sentence, N kept longer. Write all three counts, also a 0.
- Old comments (target and file mode): N deleted, N rewritten, N unchanged
- Commit messages reworded (branch mode): count and `<sha-short> <old subject>` -> `<new subject>`
- Deferred (the fix would remove data): count and one line for each
- Squashed (branch and path mode): N fixups, N `amend!` commits, N new commits, and the backup ref
- Linter: the command and its result, or `none in repo`. In file mode with no project, skip this
  line.
- Out of scope: only if slop remains outside the targets - the paths, on one line

## Mistakes - stop

- You judge comments in place instead of deleting them first. Pass 1 has no exceptions.
- You restore a comment because deletion feels risky. This is not a sufficient reason.
- You restore a comment with `git checkout` or `git restore`. Use a file edit.
- You make an edit outside prose: a renamed symbol, a changed condition, moved code.
- You delete a fact to make a sentence shorter. Make the sentence shorter instead.
- You edit files outside the mode's target.
- In branch and path mode, you fold edits or reword messages without the three helper scripts.
