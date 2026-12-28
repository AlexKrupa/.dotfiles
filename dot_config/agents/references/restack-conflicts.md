# Restack conflicts

What to do when `git-stack-sync.sh restack` exits with `3`, which means the restack stopped at a
conflict and a rebase is in progress.

- If the conflict is trivial (imports, or adjacent lines that are independent), resolve it, stage
  the files, and run `git-spice rebase continue --no-edit --no-prompt`. This continues restacking
  the whole stack. Do not use `git rebase --continue`, because it continues only the current rebase
  and can open an editor. If the restack stops again, do the same again. Then run the repo's
  validation: tests, type check, lint. Look in the `package.json` scripts, `Makefile`, `justfile`,
  `pyproject.toml`, `Cargo.toml`, and similar files. If the validation fails, stop and show the
  command and the error. List the resolved files in the report.
- Otherwise, run `git-spice rebase abort --no-prompt` and stop. List the conflicting files. The user
  decides how to resolve them.
- After the last `rebase continue` or the abort, check out the branch that the script printed:
  `git-spice branch checkout <branch> --no-prompt`.
