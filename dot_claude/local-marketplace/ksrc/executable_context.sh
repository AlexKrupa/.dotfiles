#!/usr/bin/env bash
# Usage: context.sh <hook-input.json
# Claude Code SessionStart hook. Prints the rule of context.md in a Gradle root.
# Exits 0 in all cases: a session without the rule still works.

cwd=$(jq -r '.cwd // empty') || exit 0
[[ -n $cwd ]] || exit 0
root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || root=$cwd
[[ -e $root/settings.gradle.kts || -e $root/settings.gradle ]] || exit 0

here=$(cd "$(dirname "$0")" && pwd)
jq -n --rawfile context "$here/context.md" \
  '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $context}}'
