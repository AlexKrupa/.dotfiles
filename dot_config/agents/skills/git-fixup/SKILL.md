---
name: git-fixup
description:
  Use when a change must go into an existing commit of the current branch, or when the branch has
  `fixup!` or `amend!` commits or repair commits to squash. Folds working-tree edits into the
  commits that added the lines, and squashes with a backup ref.
allowed-tools:
  - Bash(~/.config/agents/bin/git-absorb-fixes.sh *)
  - Bash(~/.config/agents/bin/git-squash-fixups.sh *)
---

# git-fixup

Folds changes into the commits of a branch, and squashes `fixup!`, `amend!`, and repair commits. Two
helper scripts do the git work. Their headers have the usage. Run each script by its absolute path.
`<parent>` in this skill is the base of the branch range `<parent>..HEAD`. The calling skill or the
task gives it.

## Git writes

Only these writes:

- `git absorb --base <parent>`, with no `--and-rebase`. Only through `git-absorb-fixes.sh`.
- `git commit --fixup=<sha>`, where `<sha>` is in `<parent>..HEAD`. A fixup for a SHA outside that
  range changes the parent history on autosquash. In that case, use a normal commit.
- If there is no fixup target, `git commit -m <msg>`.
- `git-squash-fixups.sh`. It is the only history rewrite.
- `git add <file>` for a resolved file of a squash conflict.

Never run `git rebase` yourself, except `git rebase --abort` for a squash conflict. No `git commit --amend`, no `git reset --hard`, and no
`git absorb --and-rebase`.

## Fold edits into commits

Do not run absorb, blame, or fixup by hand. Use the script:

```
~/.config/agents/bin/git-absorb-fixes.sh <parent> <file>...
```

- `<file>...`: only the files that you changed. The script stages only these files (never
  `git add -A`) and runs `git absorb`. For each file that absorb skips, it makes a fixup for the
  in-range commit that `git blame` shows most.
- The index must be empty before the call. Else the script stops.
- The script prints a keyed block: `absorb-fixups`, `blame-fixups` (with `<sha> <file>` lines),
  `needs-message` (staged files with no in-range blame target), and `staged-remaining`.
- For each `needs-message` file, write a one-line conventional commit message and run
  `git commit -m "<msg>" -- <file>`. The script does not do this step, because the message needs
  judgment.

## Squash

```
~/.config/agents/bin/git-squash-fixups.sh [--dry-run | --keep-conflict] <parent> [<repair>:<target>...]
~/.config/agents/bin/git-squash-fixups.sh --continue <backup-ref>
```

- With no squash arguments, the script squashes all `fixup!` and `amend!` commits in
  `<parent>..HEAD` into their targets.
- Give one `<repair>:<target>` squash for each repair commit. The repair commit is newer than the
  target. Both SHAs must be in `<parent>..HEAD`. Find the repair commits with the rules in
  `~/.config/agents/references/commit-history.md`.
- The script checks the squashes, saves a backup ref, and runs one
  `git rebase -i --autosquash --update-refs <parent>`. This rebase also squashes all `fixup!` and
  `amend!` commits, does the reorder, and moves the refs of the branches inside the range. Do not
  reorder in a separate step before it.
- If git-spice tracks the branch, the script also restacks the branches above it.
- The script prints `backup-ref`, `squashes-applied`, `commits-before`, `commits-after`,
  `upstack-restack`, and `result`.
- With `--dry-run` as the first argument, the script prints the plan (`dry-run`, `commits-before`,
  `planned-squashes`) and writes nothing.
- On a conflict or another failure before the restack, the script stops the rebase, restores the
  branch, and exits `1`. Then do "Conflicts".
- If only the restack of the upper branches fails, the squash stays and the script exits `1`. Report
  its error, which has the backup ref and the restack command.

### Conflicts

The squash only moves changes between commits, so the files at the end must be the same as before
it. Resolve an obvious conflict with no question:

1. Run the same command again with `--keep-conflict` as the first argument. At a conflict, it exits
   `3`, leaves the rebase in progress, and prints `backup-ref` and the files. If it exits `1`, stop
   and report the script output.
2. A conflict is obvious if the two sides and the final version of the code show only one correct
   result for this commit. Examples: imports, adjacent lines that do not depend on each other, or
   code that a later commit adds or moves. Resolve it and stage the files.
3. Run the script with `--continue <backup-ref>`. If it exits `3`, do step 2 again. At the end, it
   compares the files with the backup ref.
4. If it exits `0`, run the build or the type check of the repo on each commit that had a conflict.
   Name the resolved files in the report.

If a conflict is not obvious, run `git rebase --abort`. It restores the branch. If the files at the
end differ, or a check of step 4 fails, change nothing more. In each of these cases, report the
files, the script output, and the backup ref. The user decides.

### Squash lines

For a reply, write one line for each repair squash:

```
<src-sha> "<src subject>" -> squash into <tgt-sha> "<tgt subject>"
```

If the two commits are not adjacent, add `(reorder first)`.
