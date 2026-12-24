# Restack conflicts

What to do when `git-stack-sync.sh restack` exits `3`: the restack stopped at a conflict, and a
rebase is in progress.

- If the conflict is trivial (imports, or adjacent lines that do not depend on each other), resolve
  it, stage the files, and run `git-spice rebase continue --no-edit --no-prompt`. It continues the
  restack of the full stack. Do not use `git rebase --continue`: it continues only the current
  rebase, and it can open an editor. If the restack stops again, repeat this rule. Then run the
  repo's validation: tests, type check, lint. Look in the `package.json` scripts, `Makefile`,
  `justfile`, `pyproject.toml`, `Cargo.toml`, and similar files. If the validation fails, stop and
  show the command and the error. Name the resolved files in the report.
- Else run `git-spice rebase abort --no-prompt` and stop. Name the files of the conflict. The user
  decides how to resolve it.
- After the last `rebase continue` or the abort, check out the branch that the script named:
  `git-spice branch checkout <branch> --no-prompt`.
