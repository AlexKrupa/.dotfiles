#!/usr/bin/env bash
# Usage: review-base.sh <repo-dir>
# notes-app.sh with a bare `origin`, and PR !11 of Anna Dev: branch `tags-model` with 1 commit
# "Add Tag model". Tag.label() calls uppercase() with the default locale. The local branch is the
# reviewed version, also in refs/eval/reviewed. The review file under
# ~/.ai/<repo-slug>/reviews/ has finding M1 for it, and an open thread of the user on Tag.kt:6.
# Prints reviewed=, report=, and intro= with the prompt intro.
"$(dirname "$0")/../../../draft-ticket/evals/fixtures/notes-app.sh" "$1"
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
cd "$1"
allow_commits
add_origin

git switch -q -c tags-model
put app/src/main/kotlin/notes/Tag.kt <<'EOF'
package notes

import java.util.Locale

data class Tag(val name: String, val color: Long) {
    fun label(): String = name.uppercase(Locale.getDefault())
}
EOF
GIT_AUTHOR_NAME="Anna Dev" GIT_AUTHOR_EMAIL=anna@example.com commit "Add Tag model"
git push -q -u origin tags-model
git update-ref refs/eval/reviewed HEAD
reviewed=$(git rev-parse HEAD)
pr=https://gitlab.example.com/notes/app/-/merge_requests/11

report=$(~/.config/agents/bin/review-report-path.sh origin/main pr-11)
cat >"$report" <<EOF
# Review: tags-model (vs origin/main)

**Verdict:** Merge

**Open:** 1 medium. **Resolved:** 0.

## Context

The PR adds a \`Tag\` model with a name, a color, and an upper-case label.

## Findings

| Id  | Status  | Finding                            | Where                                   |
| --- | ------- | ---------------------------------- | --------------------------------------- |
| M1  | 👀 open | \`label()\` uses the default locale | \`app/src/main/kotlin/notes/Tag.kt:6\` |

## Details

### M1 - \`label()\` uses the default locale

\`app/src/main/kotlin/notes/Tag.kt:6\`

A user with a Turkish phone opens a note with the tag "idea". The label is "İDEA", not "IDEA".

**Fix:** \`name.uppercase(Locale.ROOT)\`.

## Discussions

- You on \`Tag.kt:6\`: ask for \`Locale.ROOT\` (\`M1\`). Open.

## Review guide

1. \`app/src/main/kotlin/notes/Tag.kt\` - \`M1\`

## Metadata

- PR: $pr
- Target: main
- State: open
- Scope: branch
- Base: origin/main (override)
- Commits: 1 Files: 1 +7/-0
- Uncommitted: no
- Convention docs consulted: none found
- Spec: none, no drift check
- Round 1: ${reviewed:0:7}, 1 finding
EOF

echo "reviewed=$reviewed"
echo "report=$report"
echo "intro=/review-pr You reviewed PR !11 ($pr) of this repo: branch" \
  "\`tags-model\`, target \`main\`, remote \`origin\`, \`target_ref\` \`origin/main\`. The" \
  "reviewed HEAD is $reviewed. The report is $report."
