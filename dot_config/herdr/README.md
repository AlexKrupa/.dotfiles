# herdr config

## What is here

| Path                      | Purpose                                                            |
| ------------------------- | ------------------------------------------------------------------ |
| `config.toml`             | All settings and keybindings                                       |
| `bin/`                    | Scripts run by keybindings and plugins                             |
| `plugins/balance-panes/`  | If a pane's process ends on its own, even out its tab              |
| `plugins/worktree-links/` | Symlink gitignored files into new worktrees                        |
| `plugins/labels/`         | Name tabs, number rows, show watch glyphs                          |
| `plugins/caffeinate/`     | Keep the Mac awake while an agent works                            |
| `plugins/nvim-sidebar/`   | Toggle a full-height nvim on the right edge, one nvim for each tab |
| `plugins/mux/`            | Run a command in a pane with no shell, for `mux.sh tab-split`      |
| `plugins/config/`         | Configuration for installed plugins                                |
| `projects.local`          | Machine-local project paths, not in the dotfiles                   |
| `forks.conf`              | Forks of installed plugins, rebased by `herdr-forks-sync`          |
| `setup.sh`                | Installs and links every plugin                                    |

herdr owns `plugins/github/`, `plugins.json`, `session.json` and the `.log` and `.sock` files. Leave
those alone.

The split and close keys run `bin/balance-panes.sh` instead of the built-in actions. It evens only
the group the pane joined or left. `bin/balance.jq` has the functions that walk the layout tree.
`bin/tests/test.sh` tests them. The close key does not close the last pane of a workspace, because a
CLI close skips `ui.confirm_close`. `prefix+shift+d` closes the workspace.

`prefix+a` opens an Android emulator in a pane on the right edge of the tab, or closes all emulator
panes of the tab. `prefix+shift+a` adds one more. The plugin is in
`~/src/me/android-tui/integrations/herdr`. On a new machine, run `build.sh` of that repo and the
`install.sh` of the plugin. The balance scripts find an emulator pane by its label `android-tui`. In a
row, it keeps its width, and the other panes share the rest.

The watchers of `labels` and `caffeinate` run only for the default herdr session, so a session of
`herdr --session <name>` gets no labels and does not keep the Mac awake. After a change of their
files, run `bin/restart-watchers.sh <plugin folder>...`.

`alt+1..9` run `plugins/labels/switch.sh`. It counts only the top-level rows of the spaces panel, so
a worktree under its checkout gets no number. `plugins/labels/spaces.jq` has the rule, and the slot
numbers in the sidebar use it too.

`alt+y`, `alt+u`, `alt+i`, `alt+o` and `alt+p` run `bin/project 1` through `bin/project 5`. Each key
focuses the workspace of its line in `projects.local`, or creates it. A second press in that
workspace goes back to the workspace of the first press, from the ID in
`$HOME/.local/state/herdr/project-back`. `bin/tests/project-test.sh` tests it.

`prefix+alt+q` runs `bin/remove-worktree.sh`. After it removes the worktree,
`bin/delete-merged-branch.sh` deletes the branch if the default branch of origin has its changes. It
also finds squash and rebase merges, from patch IDs. If git-spice tracks the branch, git-spice
deletes it, and the branches above it get its parent as their base. `prefix+alt+shift+q` also
deletes a branch that is not merged, but not if a branch is above it.
`bin/tests/delete-merged-branch-test.sh` tests it. If git removes the worktree but cannot delete its
folder, for example because a Gradle daemon writes `.gradle/` again, `bin/remove-worktree.sh`
deletes the folder and closes the workspace. `bin/tests/remove-worktree-test.sh` tests it.

`herdr-pluck` runs from a fork (https://github.com/AlexKrupa/herdr-pluck). If a clone exists at
`~/src/me/herdr-pluck`, `setup.sh` links it. If not, `setup.sh` installs the fork from GitHub.
`herdr-forks-sync` rebases only the clone. Uppercase hints open the match with `bin/pluck-open`
instead of copying it.

Type `'` and then a pluck hint to review a full file in Hunk. `bin/pluck-open` opens it next to the
source pane with `hunk.sh file`, and `ctrl+alt+a` in the Hunk pane sends the comments to the agent in
the source pane. The `path-line` pattern hints `src/Foo.kt:12`, so Hunk opens at line 12. A lowercase
hint copies the line number too. `bin/tests/pluck-open-test.sh` tests the review.

`~/.config/agents/bin/hunk.sh` opens Hunk (https://hunk.dev) in a zoomed full-height pane on the
right edge of the tab of an agent pane. `alt+a` reviews the branch against its stack parent, and
`alt+shift+a` reviews the whole stack below the branch against the trunk. Both include uncommitted
changes. On a branch with no parent, they show only the uncommitted changes. Hunk shows new commits
and edits by itself, and `hunk.sh` moves the start of the diff after a restack. With an open Hunk
pane, the keys zoom it and change its mode.

`ctrl+alt+a` sends the comments that are new or changed since the last send to the agent, and
unzooms the Hunk pane. The agent replies in the same threads with `hunk session comment add`. The
comments stay in Hunk until it closes. The extension `~/.config/hunk/extensions/save-comments.ts`
writes all threads to `~/.local/state/hunk-comments/`, one Markdown file for each review.

In Hunk, `o` opens the review in the browser, and `F6` turns on the Vim keys of
`~/.config/hunk/extensions/vim-navigation/`, a copy of the example in the Hunk repo.
`~/.config/agents/bin/hunk.test.sh` tests `hunk.sh`.

`~/.config/agents/bin/tuicr.sh` opens tuicr (https://tuicr.dev) in a zoomed full-height pane on the
right edge of the tab of an agent pane and sends its comments to that agent while tuicr stays open.
`ctrl+alt+q` sends the comments, clears them in tuicr, and unzooms the tuicr pane. It finds the
stack parent with `~/.config/agents/bin/git-diff-context.sh`. `alt+shift+q` reviews the whole stack
below the branch against the trunk, for example `origin/main`. After new commits or an amend, press
`alt+q` or `alt+shift+q` again in the tuicr pane or its agent pane to refresh it. The refresh types
`:e` in tuicr, so tuicr keeps the file and the cursor. If the key changes the mode of the pane, or
the stack parent changed, the refresh restarts tuicr. The refresh does not send comments. The new
tuicr does not show the unsent comments, so the restart copies them to the clipboard and shows a
notification. `ctrl+shift+q` reviews the MR of the branch.

## Setup

```bash
brew install herdr jq fish fd neovim sesh television go bash yazi lazygit tuicr hunk
~/.config/herdr/setup.sh
```

`setup.sh` covers plugins only, not brew and not the fork clone. It is safe to run again. On a
machine that is missing a plugin, it installs that plugin. It also finds plugins that are not in its
lists and removes them after you confirm. `herdr-upgrade` runs it after `brew upgrade herdr`. If
`setup.sh` or a `herdr-plugin.toml` changes, `chezmoi apply` runs it. The herdr server must run, or
the apply fails and the next apply tries again.

Then create `projects.local`, one absolute path per line, and press each plugin key. herdr does not
make sure that plugin action ids are correct. Only a keypress shows that an id is correct.

Fish needs three files in `~/.config/fish/conf.d/`: `herdr.fish` (runs `exec herdr` in interactive
shells), `tmux_utils.fish` (`fish_tmux_autostart false`), and `claude.fish`.

## Agent skill

Coding agents control herdr from inside a pane with the `herdr` skill:

```bash
npx skills add herdrdev/herdr --skill herdr -g
```

Docs: https://herdr.dev/docs/agent-skill/

## Back to tmux

Set `fish_tmux_autostart` back to `true`, delete `herdr.fish`, open a new terminal. Nothing in
`~/.config/tmux/` was changed.
