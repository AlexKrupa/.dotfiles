#!/usr/bin/env bash
# Usage: dotfiles.sh slug [dir]
#        dotfiles.sh context [dir]
# The only script that knows about the chezmoi dotfiles. A folder is live dotfiles when chezmoi
# manages it. dir defaults to the current folder.
# slug: prints the ~/.ai/ slug of the chezmoi source repo. Work on the live files and work in the
#   source repo share one folder. Exits 1 if the folder is not live dotfiles.
# context: prints a note for the agent, or nothing if the folder is not live dotfiles.
# Writes nothing. Exit codes: 0 ok, 1 not live dotfiles (slug only).
set -euo pipefail

bin="$(cd "$(dirname "$0")" && pwd)"
cmd="${1:?usage: dotfiles.sh slug|context [dir]}"
dir="${2:-$PWD}"

is_live() { command -v chezmoi >/dev/null && chezmoi source-path "$dir" >/dev/null 2>&1; }

case "$cmd" in
  slug)
    is_live || exit 1
    source_dir="$(chezmoi source-path)"
    (cd "$source_dir" && "$bin/../watchd/bin/repo-slug.sh")
    ;;
  context)
    is_live || exit 0
    printf '%s\n' "This folder has live dotfiles that chezmoi manages." \
      "Edit the files here, not the chezmoi source repo ($(chezmoi source-path))." \
      "After the work, run \`chezmoi re-add\` with the changed paths."
    ;;
  *) echo "dotfiles.sh: unknown command: $cmd" >&2; exit 1 ;;
esac
