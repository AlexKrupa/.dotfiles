#!/usr/bin/env bash
# Usage: stack-scope.sh <repo-dir>
# The repo of stacked-branch.sh, tracked by git-spice: main <- feat/median <- feat/mode (checked out).
# With `/review-diff stack`, the parent is origin/main, and both defects are in scope:
#   src/math/Median.kt:5  wrong median for even sizes - belongs to feat/median
#   src/math/Mode.kt:4    `maxBy` throws on an empty list - belongs to feat/mode
source "$(dirname "$0")/stacked-branch.sh"

git-spice repo init --trunk main --remote origin --no-prompt
git-spice branch track feat/median --base main --no-prompt
git-spice branch track feat/mode --base feat/median --no-prompt
