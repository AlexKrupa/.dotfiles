#!/bin/sh
# The Claude Code plugin of watchd has the new name kamaji. This script runs after chezmoi writes
# settings.json, because the uninstall edits that file.
command -v claude >/dev/null || exit 0
claude plugin uninstall watchd@agents --scope user >/dev/null 2>&1 || true
