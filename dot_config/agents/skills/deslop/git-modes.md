# deslop - git modes

Use this file in all modes except reply mode. `SKILL.md` has the rule files and the modes.

## Scope

The base is the commit that you compare against to see which comments the target added (see the
comment pass). The working-tree modes are uncommitted, staged, the two branch- modes, and target.

The diff modes (branch, uncommitted, staged, and the branch- modes) include:

- Markdown and other docs that the diff changed
- Comments and docstrings that the diff changed
- Commit subjects and bodies in `<parent>..HEAD` - branch mode only

**Out of scope:** code, identifiers, string literals, tests, generated files, vendored files, PR
descriptions, and MR descriptions. Files outside the mode's target are also out of scope.

If the user asks for specific text, that text is in scope, even if it is on the out-of-scope list.
In a string literal, edit only the text between the quotes, not the code around it. This still
counts as editing prose only.

## Judgment call

Apply each fix that keeps all the facts. Ask first only if the fix removes a fact.

Test: does the reader lose information that the surrounding code or docs do not show?

| Apply immediately                                   | Ask first                              |
| --------------------------------------------------- | -------------------------------------- |
| Banned words, filler transitions, marketing diction | Deletion of a paragraph or a section   |
| Em-dashes, smart quotes                             | Removal of a caveat or a version note  |
| Same content, shorter sentence                      | Removal of the only example of a thing |
| Reflow to 100 chars, heading case, list structure   | Merge or deletion of a full doc        |

Do not touch Markdown links in files. The plain-URL rule is for replies only.

Ask with **one** grouped prompt at the end, with one item per finding.

When you update prose, replace obsolete text instead of adding a correction next to it. The final
document should read as if it had always been correct.

This table does not apply to comments. They go through the comment pass, which never asks.

## Comments: delete first, then justify

If you judge a comment while it is still in place, you will tend to keep it. Delete it first, then
restore it only if it passes the test below. Do the two passes in this order and never merge them.

An added comment is one that does not exist at the mode's base (see "Modes" in `SKILL.md`). An old
comment is one that does.

**Pass 1 - delete all of them.** In the target, delete each added comment and docstring. Do not
evaluate them or read them first, and do not make exceptions. Do not change code lines. Do not stage
anything: pass 2 reads the deletions from the working tree.

Pass 1 does not delete old comments:

- If the diff changed an old comment, pass 2 examines only the changed lines, with the same
  questions. Delete each changed line that fails question 1. Keep the unchanged lines.
- In target mode, pass 2 also examines each old comment in the target that the diff did not change.
  In file mode, pass 2 examines all comments in the target. Ask the same questions about the whole
  comment, without deleting it first. If it fails question 1, delete it. If it passes question 1 and
  follows the rule files, leave it unchanged.

**Pass 2 - one comment at a time.** Look at each deleted comment together with the surrounding code.
In branch and path mode, run `git diff -U8 -- <file>...`. In the working-tree modes, run
`git diff --no-index -U8 <copy> <file>` for each file, with the copies from step 3 of the
working-tree loop. Process them in diff order, one comment per step. For each comment, answer these
questions in order. Stop at the first one that settles it.

1. **Is it redundant?** Does it look unrelated to the code at that location? Can a reader infer it
   from that code? If either answer is yes, the comment **stays deleted**. This is the default.
2. **Does it fit in one simple sentence?** If the comment is already one simple sentence that
   follows the rule files, restore it unchanged. If it is longer but would fit in one sentence,
   state the point in a new one-line comment instead of trimming the original.
3. **If not:** shorten the comment and rewrite it according to the rule files. Explain why, not
   what. Leave out history, filler, and banned words.

Never ask question 2 or 3 about a comment that failed question 1.

Restore or write a comment with a file edit. Never use git to restore it.

A comment passes question 1 only if it says something the code cannot show:

- a reason
- a constraint that is not visible at this line
- a workaround and its cause
- a contract that callers use
- a link to an issue or a spec

"It explains what the function does" is not a good enough reason, because the function already shows
that.

Skip question 1 for docstrings that the repo requires (public API, a doc linter). Start at question
2 and reduce them to one line.

Expect to delete most comments, and to keep almost all of the rest as one sentence. If you kept most
of them, you were too lenient. Do pass 2 again.

Never ask the user about a comment. Deletion is the default. The user can see each deletion in the
diff between the backup ref and the branch, or in `git diff` in the working-tree modes.

## Branch and path loop

0. **Precondition:** `git status --porcelain` must print nothing. If it does not, show the dirty
   paths and tell the user to commit or stash them. Do not stash automatically.
1. Read the rule files and this file (see `SKILL.md`).
2. Find the base. Do this even with path args, because step 7 needs `<parent>`. Path args only
   change the targets. If the arguments have `parent <ref>`, `<parent>` is `<ref>`, and you can skip
   the script. Otherwise, run:

   ```
   ~/.config/agents/bin/git-diff-context.sh --parent-only
   ```

   Use its `parent:` value as `<parent>`. Do not calculate it again.

3. Collect the targets. Use `git diff --name-only <parent>...HEAD`, filtered to the files that hold
   prose. Use `git log --format='%H %s%n%b' <parent>..HEAD` for the messages.
4. Edit the prose in place. Edit prose only. If you change one code line, you went too far.
5. Run the comment pass on the code files in scope. Do both passes, in order.
6. For each message that needs a rewrite, write the full new message (subject, empty line, body) to
   a temp file. Then run:

   ```
   <skill folder>/git-reword-fixup.sh <parent> <sha> <message-file>
   ```

   The script creates the `amend!` commit. It stops if the sha is out of range, the subject is a
   duplicate, or the index is dirty. Do not create `amend!` commits by hand.

7. Absorb the file edits. Pass only the files you edited in this pass:

   ```
   ~/.config/agents/bin/git-absorb-fixes.sh <parent> <file>...
   ```

   Commit its `needs-message` files as described in the `git-fixup` skill.

8. If the repo lints prose, run the linter on the touched files. Examples: markdownlint, vale, a
   formatter with a comment width. If the repo has no linter, tell the user. Do not make up a
   command.
9. If steps 6 and 7 made commits, squash them. Do not ask first:

   ```
   ~/.config/agents/bin/git-squash-fixups.sh <parent>
   ```

   If it exits non-zero, follow the `git-fixup` skill.

## Working-tree loop

Use this loop in the uncommitted, staged, branch-uncommitted, branch-staged, and target modes. The
tree can be dirty. The user's changes stay where they are, in the working tree or in the index.

1. Read the rule files and this file (see `SKILL.md`).
2. Get the scope:

   | Mode               | Command                                                                |
   | ------------------ | ---------------------------------------------------------------------- |
   | uncommitted        | `~/.config/agents/bin/git-diff-context.sh --uncommitted`               |
   | staged             | `~/.config/agents/bin/git-diff-context.sh --staged`                    |
   | branch-uncommitted | `~/.config/agents/bin/git-diff-context.sh --uncommitted --with-branch` |
   | branch-staged      | `~/.config/agents/bin/git-diff-context.sh --staged --with-branch`      |
   | target             | `~/.config/agents/bin/git-diff-context.sh`                             |

   Use its `parent:` value as the base and its `diff-command` for the diff. In the uncommitted
   modes, each `??` line in `## Uncommitted` is an untracked file. All of its comments are added. In
   target mode, if the helper stops because the branch has no diff, use `HEAD` as the base.

3. Collect the targets. In the diff modes, use the `diff-command` with `--name-only`, plus the
   untracked files, filtered to the files that hold prose. In target mode, find the text the user is
   referring to. If you find none, or more than they could have meant, ask before you edit. Then
   copy each target file to a temp dir. Pass 2 of the comment pass diffs against these copies.
4. Edit the prose in place. Edit prose only. If you change one code line, you went too far.
5. Run the comment pass on the code files in scope. In target mode, `git diff <base> -- <file>`
   shows the added comments. An untracked file has only added comments.
6. If the repo lints prose, run the linter on the touched files, as in step 8 of the branch and path
   loop.

## File loop

Use this loop in file mode. Do not use git commands or helper scripts.

1. Read the rule files and this file (see `SKILL.md`).
2. Collect the targets: the files at the path args, or the text the user is referring to. A
   directory arg includes the files in it that hold prose. If you find none, or more than they could
   have meant, ask before you edit. 3. Edit the prose in place. Edit prose only. If you change one
   code line, you went too far.
3. Run the comment pass on the code files in scope. All comments are old.
4. If the files are in a project that lints prose, run the linter on the touched files, as in step 8
   of the branch and path loop.

## Summary (git modes)

Print only these lines, in this order. Skip lines that do not apply to the mode. If there are
deferred items, print the grouped prompt after them. Do not add an intro line, quoted comments, or
other lists. The fixups or `git diff` show each edit.

- Files changed: count and one line for each
- Comments: N deleted, N kept as one sentence, N kept longer. Write all three counts, even if one
  is 0.
- Old comments (target and file mode): N deleted, N rewritten, N unchanged
- Commit messages reworded (branch mode): count and `<sha-short> <old subject>` -> `<new subject>`
- Deferred (the fix would remove information): count and one line for each
- Squashed (branch and path mode): N fixups, N `amend!` commits, N new commits, and the backup ref
- Linter: the command and its result, or `none in repo`. In file mode with no project, skip this
  line.
- Out of scope: only if slop remains outside the targets - the paths, on one line

## Mistakes - stop

- You judge comments in place instead of deleting them first. Pass 1 has no exceptions.
- You restore a comment only because deleting it feels risky.
- You restore a comment with `git checkout` or `git restore`. Use a file edit.
- You edit something other than prose: a renamed symbol, a changed condition, moved code.
- You drop a fact to shorten a sentence. Shorten the wording instead.
- You edit files outside the mode's target.
- In branch and path mode, you absorb edits or reword messages without the three helper scripts.
