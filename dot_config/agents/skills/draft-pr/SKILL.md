---
name: draft-pr
description:
  Writes one pull request draft (title, description, metadata, review comments) as a Markdown
  file under ~/.ai/<repo>/prs/, for any forge. If the user calls /draft-pr, or if the instructions
  of another skill tell you to run draft-pr, run it. Do not run it for other requests about pull
  requests.
argument-hint: "[draft] [notes]"
allowed-tools:
  - Bash(~/.config/agents/bin/git-diff-context.sh *)
  - Bash(~/.config/agents/bin/git-squash-fixups.sh *)
  - Bash(~/.config/agents/bin/pr-path.sh *)
  - Bash(~/.config/agents/skills/draft-pr/pr-draft-reuse.sh *)
---

# draft-pr

Writes one forge-independent PR draft as a Markdown file: metadata, title, description, and review
comments. This skill does not publish the draft. A person or a wrapper skill (for example a GitLab
`/mr` skill) does that.

Before writing the draft, it prepares the branch: it syncs and restacks with git-spice, and squashes
repair commits. The reviewer gets a clean branch and a description that matches it.

The goal is a PR that is easy to review. Give reviewers all the relevant facts, but keep it short.

## Arguments

- `draft`: write `draft: true` in the metadata. Without it, write `draft: false`.
- Any other text is notes from the user: how they tested, links, questions for reviewers.

## Workflow

### 1. Preflight

```sh
git status --porcelain
git branch --show-current
```

Stop with one line when:

- the directory is not in a git repo
- the working tree has changes, including untracked files. List the paths. Do not stash, because
  work in a stash is easy to lose track of.
- there is no current branch (detached HEAD), or the branch is mainline: `main`, `master`,
  `develop`, or the git-spice trunk

The git-spice trunk is the `trunk` field of `git show refs/spice/data:repo`. Read it only if
`git rev-parse --verify -q refs/spice/data` succeeds. Do not run a `git-spice` command to find it.

### 2. Branch preparation

Add `--no-prompt` to every `git-spice` command, because a prompt blocks a session that has no
terminal. Put it after the subcommand, so that the command still matches permission rules such as
`git-spice log:*`.

```sh
git-spice log short --json --no-prompt
```

If you had to set up git-spice in the repo, say so in the cleanup line. If the command fails, skip
the git-spice commands in this step and in step 3, and say so in the cleanup line.

If no output object has `"name"` equal to the current branch, git-spice does not track the branch.
Run:

```sh
git-spice downstack track --no-prompt
```

It tracks the current branch and each untracked branch below it, down to trunk or to a tracked
branch. `branch track` is not enough, because it uses the nearest tracked branch as the base, which
is trunk if nothing in the stack is tracked. List each branch you tracked and its base in the
cleanup line. If the command fails, skip the git-spice commands as above.

Then run:

```sh
~/.config/agents/bin/git-stack-sync.sh restack
```

The script runs `git-spice repo sync`, which pulls mainline and deletes the local branches whose PRs
are merged. Then it rebases each branch of the stack on its base, including the other branches of a
fork. If the branch is not in a stack, it rebases only that branch. If the script warns that the
sync failed, for example because there is no network, continue and mention it in the cleanup line.
Exit codes:

- `0`: continue.
- `1`: stop and show its output.
- `2`: a branch of the stack is checked out in another worktree. The script did not restack
  anything, and it prints `<branch> <path>` for each of these branches. Continue without restacking.
  Do not push, and do not touch the other worktree. Put each branch and its path under "Needs you"
  in the reply.
- `3`: a conflict. Follow `~/.config/agents/references/restack-conflicts.md`. List the resolved
  files in the cleanup line.

Then run `git-spice log short --json --no-prompt` again. `repo sync` can delete the branch below and
move the current branch onto mainline, so the first output may be out of date.

### 3. Commit cleanup

A PR branch must always have a clean history. Do this step without asking the user.

1. Run `~/.config/agents/bin/git-diff-context.sh` and get `parent` from its output.
2. Read `~/.config/agents/references/commit-history.md` and apply its rules to `<parent>..HEAD`.
3. If the rules flag commits, or a subject in the range starts with `fixup!` or `amend!`, run the
   script with the merge base, not with `parent`. If step 2 was skipped, `parent` can be a newer
   `origin/main`, and the script would rebase the branch onto it:

   ```sh
   ~/.config/agents/bin/git-squash-fixups.sh "$(git merge-base <parent> HEAD)" [<repair>:<target>...]
   ```

   Pass one `<repair>:<target>` for each flagged commit. The `git-fixup` skill explains what the
   script does and how to handle a non-zero exit code. If the squash still fails after that, stop. A
   `fixup!` commit whose target is below `parent` cannot be squashed. Mention it in the cleanup
   line.

### 4. Reuse check

```sh
~/.config/agents/bin/pr-path.sh
~/.config/agents/skills/draft-pr/pr-draft-reuse.sh <file> <parent>
```

`<file>` is the `file` value of `pr-path.sh`. `<parent>` is the `parent` value of step 3. The script
prints `reuse`, `reason`, `diff-base`, and `diff-head`. It prints `reuse: yes` if the branch's own
diff has not changed since the draft was last written in full. Rebasing onto a new base does not
count as a change.

- `reuse: yes`: skip steps 5 to 7. In the file, set `base` (see "File format"), `draft` from the
  arguments, `diff-base`, and `diff-head`. If the file has no `visual-change`, read the diff and add
  it. Add the notes from the arguments to the relevant sections, for example Testing. Do not rewrite
  the other sections, and keep the user's edits. Write "draft reused, no content change" in the
  cleanup line. Go to step 8.
- `reuse: no`, or the user asks for a new draft: continue with step 5.
- If the script exits `1`, stop and show its error.

### 5. Analysis

If step 3 changed commits, run `git-diff-context.sh` again. Then read:

- the commit log and the output of the emitted `diff-command`
- the conversation and the notes from the arguments
- any sources the user refers to: a ticket, a plan, a spec, a URL
- if the diff alone does not explain a change, the code around the diff

Read enough to identify the changes, the high-impact changes, the focus files, the value of
`visual-change` (see "File format"), and the code that needs review comments. Do not look for
defects, because `review-diff` does that.

### 6. Local conventions

Skip this step if a calling skill tells you to ignore local conventions.

- PR template: `.github/pull_request_template.md`, `.github/PULL_REQUEST_TEMPLATE/`, or
  `.gitlab/merge_request_templates/`. If one exists, use its sections instead of those in
  "Description", and fill them with the content rules of this skill.
- Title convention: `CONTRIBUTING.md`, and the last 20 subjects on mainline
  (`git log --first-parent --format=%s -20 <mainline>`). If they show a pattern, for example a
  ticket prefix or a type prefix, use it.

### 7. Write the file

Write the draft to the `file` path of step 4. If the file exists, edit it, and keep the user's text
where it still matches the diff. List the replaced sections in the cleanup line. Set `diff-base` and
`diff-head` from the output of step 4. Put media files, if any, in the `media` path of `pr-path.sh`,
and create that directory.

### 8. Reply

See "Reply".

## File format

```markdown
---
type: fix
draft: false
base: main
ticket: ABC-123
breaking: false
visual-change: false
diff-base: 3f9c2a1d8e7b6a5f4c3d2e1f0a9b8c7d6e5f4a3b
diff-head: 8a7b6c5d4e3f2a1b0c9d8e7f6a5b4c3d2e1f0a9b
---

# Fix crash when the user rotates the note editor

## Context

[ABC-123: App closes on rotation in the note editor](https://example.com/ABC-123)

The editor keeps the note text in a field that the system clears on rotation.

## Changes

The editor keeps the note text in saved state. A rotation keeps the text.

## Testing

- New unit test for the saved state.
- Rotated the editor on an emulator with a long note.

---

# Review comments

## `app/src/main/kotlin/notes/editor/NoteEditor.kt:42`

Start here. This is the core change.
```

- The first H1 is the title. The description is all text between the title and `# Review comments`.
  A wrapper splits the file on the `# Review comments` heading.
- Prose in the file can be wrapped. Before publishing the text as a description or a comment, not as
  an `.md` file, join the wrapped lines with
  `prettier --no-config --prose-wrap never --parser markdown < <file>`. It prints the text, and
  the draft file stays wrapped. Without it, GitHub shows each line break as a new line.
- The `---` line before `# Review comments` is only a visual separator. Leave an empty line above
  it, otherwise Markdown turns the previous paragraph into a heading.
- If there are no review comments, omit both the `---` line and the `# Review comments` part.

Metadata fields, which the wrapper uses to choose labels on its platform:

- `type`: one of `feature`, `fix`, `refactor`, `chore`, `docs`, `test`, `build`, `perf`.
- `draft`: from the arguments.
- `base`: the `parent` of the last `git-diff-context.sh` run, without the remote prefix
  (`origin/main` becomes `main`). The script reads the stack parent from git-spice after the sync.
- `ticket`: the `ticket` value of `pr-path.sh`, else the id from the sources of step 5. If there is
  no ticket, omit the field.
- `breaking`: `true` only for a contract break or a stored data change from "High-impact changes".
- `visual-change`: required. `true` if the diff changes layouts, UI components, styles, themes,
  icons, or user-visible strings. Otherwise `false`. Wrapper skills read this before they publish.
- `diff-base`, `diff-head`: the merge base and the head of the branch at the last full write. Only
  step 4 uses them.

## Content rules

### General

- Write in English.
- Use short paragraphs.
- Use a list for separate, parallel items: links, files, test steps, independent changes. If the
  sentences explain a single idea, for example a cause and its effect, or the steps of one flow,
  write a paragraph.
- Do not use a list for a single item. Write `On an emulator, a search for "milk" finds the note.`,
  not `- On an emulator, a search for "milk" finds the note.` This applies to every section,
  including Testing and Out of scope.
- Write only what the sources support. A small change needs only a short description.
- Leave out optional sections that would be empty. Do not write "None" or "N/A".
- Give every link a text, for example `[ABC-123: Ticket title](url)`. Never paste a bare URL.

### Title

- Say what changes, not how: "Change foo to get bar", "Fix the foo crash on rotation".
- Use implementation terms only if the change itself is an implementation detail, for example build
  or infrastructure work.
- At most about 72 characters. No prefix, unless the local convention uses one.

### Description

Sections, in this order:

1. **Context** (required): why the change is needed, in 1-3 sentences. Link to what prompted it: the
   ticket, an issue, a design (for example Figma). Put the link above the text. If there are
   several, use a list.
2. **Changes** (required): what changes in behavior, UX, API, and data, at a high level. Mention
   implementation details only if they have a high impact. If you relied on external docs, internal
   docs, or an API reference, link to them next to the change they explain.
   - Diagrams (optional): if the change adds, removes, or changes relationships between build units
     or types, add the diagrams. Find a review file in `~/.ai/<repo>/reviews/` with the branch in
     its title `# Review: <branch> (vs <parent>)`. If its file time is later than the tip commit
     (`git log -1 --format=%ct`), copy its "Boundary changes" and "Structure changes" diagrams.
     Otherwise, draw the diagrams. **REQUIRED SUB-SKILL:** Use `diagram` to draw them.
   - `### High-impact changes` (optional) at the end of Changes. Use the criteria in
     `~/.config/agents/references/review-guide.md`, section "High-impact changes". Most PRs have
     none.
3. **How to review** (optional): include this unless the diff is a simple change. Use the focus
   files and their order from `~/.config/agents/references/review-guide.md`, section "Focus files".
   If there are 2 or more commits and each one is useful on its own, recommend reviewing commit by
   commit.
4. **Testing**: the automated tests from the diff, and the manual testing from the conversation or
   the notes. Keep it short. Do not make up manual steps. If no source says how the change was
   tested, omit the section and add a manual check line to the reply.
5. **Media** (optional): screenshots and videos.
   - Put a comparison (before and after, light and dark) in a table, with one column for each state.
   - Images: `<img src="<branch-slug>/after.png" alt="..." width="300">`. Videos:
     `![alt](<branch-slug>/demo.mp4)`.
   - Use a width of approximately 300 px for portrait screenshots and phone videos, also in tables.
   - The relative paths are placeholders, so that the media shows up in a local Markdown preview.
     Before publishing, the wrapper uploads each file, replaces the path with the uploaded URL, and
     adapts the syntax if its platform needs it.
   - When the diff changes reference images of screenshot tests, do not embed them. Write one line
     that points the reviewer to the image diffs in the changed files.
6. **Out of scope** (optional): only for clear cases, such as the next branches of a stack or an
   important decision not to do something. Leave out small decisions and anything that only makes
   sense in the agent conversation.
7. **Questions for reviewers** (optional): include this if the user asks for it or provides
   questions.

### Review comments

- Each comment is an H2 with `` `path:line` `` or `` `path:start-end` ``. Use line numbers from the
  new side of the diff. The comment text goes below the heading.
- For a comment about a block, for example a function, use a range that covers the block, not only
  its first line, its doc comment, or its signature. If the block is long, cover only the part the
  comment is about.
- Use them for context that helps during the review: "start here", "moved code, no changes", "I
  chose X over Y because Z", "check this edge case", "this part is important".
- If the explanation is still useful after the merge, it belongs in a code comment. Add a review
  comment as well only to draw attention to the code.
- Usually write 0-3 comments. Only large or high-impact changes need more, which is rare.

## Reply

1. The PR title. Do not print the file content, because the user will open the file.
2. One line for each item that applies, with its marker:
   - 🧹 Cleanup: the tracked branches and their bases, sync, restack, the squashed commits and the
     backup ref. Or "no git-spice, preparation skipped".
   - ✂️ Split suggestion: some commits could be reviewed and merged separately, for example a
     refactor and a behavior change, or two independent features. Decide based on this, not on the
     line count. A mechanical refactor of many files is not a reason to split. Suggest
     `git-spice branch split`.
   - ⚠️ Needs you: each branch of the stack in another worktree, with its path. Suggest that the
     user finish the work there, detach its HEAD or remove the worktree, then continue on the branch
     in this worktree.
   - 🚧 Draft suggestion: the description has high-impact changes, or the diff has high-risk code
     (concurrency, security, data migration).
   - 🧪 Manual check: the change is user-visible, and no source says how it was tested. List the
     steps to test it.

3. If all of these are true, write the question
   `📸 Capture <the changed screens or flow> for the description?` on its own line:
   - `visual-change` is `true`.
   - The description has no media.
   - The diff changes no reference images of screenshot tests.

   Capture only after the user says yes. Use a media capture skill for the app's platform if there
   is one. If a wrapper skill is running this one, ask before the wrapper publishes.

4. The last line: `` 📄 PR draft: `<path>` ``.

If the user asks for changes, edit the same file. Every reply that changes the file ends with the
`📄 PR draft:` line.
