#!/bin/sh
# Moves the clone and the local data of watchd to its new name, kamaji. It skips a part that is not
# there, so it is safe to run again after a failure.
set -eu

old=$HOME/src/me/watchd
new=$HOME/src/me/kamaji
state=${XDG_STATE_HOME:-$HOME/.local/state}

# Fails before any move, so that watchd continues to work.
if [ -d "$old/.git" ]; then
  if [ -e "$new" ]; then
    echo "kamaji: $old and $new both exist. Remove one, then run chezmoi apply" >&2
    exit 1
  fi
  # .chezmoiexternal.toml has no entry for the clone while the old folder exists.
  git -C "$old" pull -q --ff-only
  if [ ! -d "$old/skills/kamaji" ]; then
    echo "kamaji: $old has no rename commit. Update its main branch, then run chezmoi apply" >&2
    exit 1
  fi
fi

# A client starts the daemon again while the program exists.
rm -f "$HOME/.local/bin/watchd"
# A hook that lives longer than its `watchd wait` wakes its agent session with an error.
pkill -KILL -f "$old/integrations/claude-code/wait.sh" || true
pkill -f "$old/integrations/herdr/watch.sh watch" || true
pkill -f "$HOME/.local/bin/watchd " || true
tries=0
while pgrep -f "$HOME/.local/bin/watchd " >/dev/null && [ "$tries" -lt 50 ]; do
  sleep 0.1
  tries=$((tries + 1))
done
if command -v herdr >/dev/null; then
  herdr plugin unlink local.watchd >/dev/null 2>&1 || true
fi

# move <old path> <new path>
move() {
  [ -e "$1" ] || return 0
  if [ -e "$2" ]; then
    echo "kamaji: $1 stays, because $2 exists" >&2
    return 0
  fi
  mv "$1" "$2"
}

# The installer replaces only the links into its own clone.
for link in "$HOME"/.claude/skills/*; do
  case $(readlink "$link" || true) in
    "$old"/skills/*) rm "$link" ;;
  esac
done

if [ -d "$old/.git" ]; then
  mv "$old" "$new"
  git -C "$new" remote set-url origin https://github.com/AlexKrupa/kamaji.git
  git -C "$new" worktree repair
fi

move "$state/herdr-watchd" "$state/herdr-kamaji"
move "$state/watchd" "$state/kamaji"
move "$HOME/.ai/watchd" "$HOME/.ai/kamaji"

if [ -d "$state/kamaji" ]; then
  move "$state/kamaji/watchd.log" "$state/kamaji/kamaji.log"
  find "$state/kamaji" -type f -name '*.json' -exec \
    env OLD="$old" NEW="$new" perl -pi -e 's{\Q$ENV{OLD}\E(?=["/])}{$ENV{NEW}}g' {} +
  # The name of a worktree record is a hash of the worktree path.
  record() { printf '%s' "$1" | shasum | cut -c1-12; }
  move "$state/kamaji/worktrees/$(record "$old").json" "$state/kamaji/worktrees/$(record "$new").json"
fi

# The config of each repo, and its links in the worktrees of the repo.
{
  jq -r '.repos[]' "$state/kamaji/repos.json" 2>/dev/null || true
  find "$HOME/src" -maxdepth 4 -name .watchd.toml -exec dirname {} \; 2>/dev/null || true
} | sort -u | while IFS= read -r repo; do
  main=
  git -C "$repo" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' |
    while IFS= read -r worktree; do
      main=${main:-$worktree}
      if [ -L "$worktree/.watchd.toml" ]; then
        ln -sfn "$main/.kamaji.toml" "$worktree/.kamaji.toml"
        rm "$worktree/.watchd.toml"
      else
        move "$worktree/.watchd.toml" "$worktree/.kamaji.toml"
      fi
    done
done
