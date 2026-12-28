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
helper scripts do the git work. Usage is described in their headers. Run each script by its absolute
path. `<parent>` is the base of the branch range `<parent>..HEAD`. It comes from the calling skill
or the task.

## Git writes

Only these are allowed:

- `git absorb --base <parent>`, without `--and-rebase`, and only through `git-absorb-fixes.sh`.
- `git commit --fixup=<sha>`, where `<sha>` is in `<parent>..HEAD`. For a SHA outside that range,
  use a normal commit, because autosquash would change the parent history.
- If there is no fixup target, `git commit -m <msg>`.
- `git-squash-fixups.sh`. This is the only way to rewrite history.
- `git add <file>` for a file you resolved in a squash conflict.

Never run `git rebase` yourself, except `git rebase --abort` for a squash conflict. No
`git commit --amend`, no `git reset --hard`, and no `git absorb --and-rebase`.

## Fold edits into commits

Do not run absorb, blame, or fixup by hand. Use the script:

```
~/.config/agents/bin/git-absorb-fixes.sh <parent> <file>...
```

- `<file>...`: only the files that you changed. The script stages only these files (never
  `git add -A`) and runs `git absorb`. For each file that absorb skips, it creates a fixup for the
  in-range commit that shows up most in `git blame`.
- The index must be empty before the call. Otherwise, the script stops.
- The script prints a keyed block: `absorb-fixups`, `blame-fixups` (with `<sha> <file>` lines),
  `needs-message` (staged files with no in-range blame target), and `staged-remaining`.
- For each `needs-message` file, write a one-line conventional commit message and run
  `git commit -m "<msg>" -- <file>`. The script cannot do this for you, because writing the message
  takes judgment.

## Squash

```
~/.config/agents/bin/git-squash-fixups.sh [--dry-run | --keep-conflict] <parent> [<repair>:<target>...]
~/.config/agents/bin/git-squash-fixups.sh --continue <backup-ref>
```

- Without squash arguments, the script squashes all `fixup!` and `amend!` commits in
  `<parent>..HEAD` into their targets.
- Pass one `<repair>:<target>` for each repair commit. The repair commit must be newer than the
  target. Both SHAs must be in `<parent>..HEAD`. Find the repair commits with the rules in
  `~/.config/agents/references/commit-history.md`.
- The script checks the squashes, saves a backup ref, and runs one
  `git rebase -i --autosquash --update-refs <parent>`. This rebase also squashes all `fixup!` and
  `amend!` commits, reorders commits as needed, and moves the refs of branches inside the range. Do
  not reorder them yourself beforehand.
- If git-spice tracks the branch, the script also restacks the branches above it.
- The script prints `backup-ref`, `squashes-applied`, `commits-before`, `commits-after`,
  `upstack-restack`, and `result`.
- With `--dry-run` as the first argument, the script prints the plan (`dry-run`, `commits-before`,
  `planned-squashes`) and does not change anything.
- On a conflict or another failure before the restack, the script stops the rebase, restores the
  branch, and exits `1`. Then follow "Conflicts".
- If only the restack of the upper branches fails, the script keeps the squash and exits `1`. Report
  its error, which has the backup ref and the restack command.

### Conflicts

The squash only moves changes between commits, so the files must end up the same as before. Resolve
obvious conflicts without asking:

1. Run the same command again with `--keep-conflict` as the first argument. At a conflict, it exits
   `3`, leaves the rebase in progress, and prints `backup-ref` and the files. If it exits `1`, stop
   and report the script output.
2. A conflict is obvious if, given both sides and the final version of the code, there is only one
   correct result for this commit. Examples: imports, adjacent lines that are independent, or code
   that a later commit adds or moves. Resolve it and stage the files.
3. Run the script with `--continue <backup-ref>`. If it exits `3`, repeat step 2. When it finishes,
   it compares the files with the backup ref.
4. If it exits `0`, run the repo's build or type check on each commit that had a conflict. List the
   resolved files in the report.

If a conflict is not obvious, run `git rebase --abort`. It restores the branch. If the files differ
at the end, or a check in step 4 fails, do not change anything else. In all these cases, report the
files, the script output, and the backup ref, and let the user decide.

### Squash lines

For a reply, write one line for each repair squash:

```
<src-sha> "<src subject>" -> squash into <tgt-sha> "<tgt subject>"
```

If the two commits are not adjacent, add `(reorder first)`.
