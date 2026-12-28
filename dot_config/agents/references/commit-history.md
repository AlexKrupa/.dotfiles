# Commit history rules

Shared by `review-me` and `draft-pr`. Use these rules to find branch commits that should be squashed
into an earlier branch commit. Each skill decides how to confirm and report the squashes. Both
rewrite history only with `~/.config/agents/bin/git-squash-fixups.sh`.

Goal: each branch commit is useful on its own. Look only for commits that need to be squashed.

## Input

```
git log --reverse --format='%h %s' <parent>..HEAD
git log --reverse --name-only --format='--- %h %s' <parent>..HEAD
```

## Flag a commit if one of these is true

- **Repair subject** - the subject or body says it fixes an earlier branch commit: "fix typo",
  "address review", "oops", "forgot", "adjust X", "revert of <earlier commit>".
- **Placeholder subject** - `wip`, `tmp`, `fix`, `stash`, `.`, or a subject that does not say what
  the commit adds.
- **Repair content** - the commit only changes lines that an earlier branch commit added, and adds
  nothing new of its own.

Find the target: the earlier branch commit that added the lines that this commit changes. Use
`git blame` if the subject does not say which one. If the target is not in the range, do not flag
the commit.

## Never flag

- A commit that is useful on its own, even a small one.
- Merge commits, and all commits at or below `<parent>`.
- `fixup!` and `amend!` commits. `--autosquash` already handles them.
- A commit that is too large or mixes several concerns. These rules are not for splitting commits.
