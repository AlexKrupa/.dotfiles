#!/usr/bin/env bash
# Usage: re-review-old-format.sh <repo-dir>
# re-review.sh with the previous report in the old format: severity sections, a finding M2 with the
# `(fixed)` mark, an out-of-scope mention of src/Row.kt, and a "Fixes applied" section.
# Tests: the re-review writes the report in the new format and keeps all ids and states.
# Prints `previous_report=<path>` on stdout.
report="$("$(dirname "$0")/re-review.sh" "$1" | sed -n 's/^previous_report=//p')"
cat >"$report" <<EOF
# Review: feat/csv-import (vs origin/main)

**TLDR:** Fix then merge. A malformed CSV row crashes the whole import (\`H1\`).

**Counts:** 0 critical, 1 high, 2 medium, 1 low

---

- Author: Test Dev
- Base: origin/main (default-branch)
- Commits: 1 Files: 3 +22/-0
- Uncommitted: no
- Generated: $(date +%F)
- Convention docs consulted: README.md

## Review guide

1. \`src/CsvImport.kt\` - new import entry point, has \`H1\`

Then: \`src/Totals.kt\` sum helpers, has \`M1\` and \`L1\`. \`src/Money.kt\` one-line helper.

## Findings

### High

- **H1** \`src/CsvImport.kt:11\` - malformed row crashes the import
  What: A line with fewer than two fields throws \`IndexOutOfBoundsException\`, and a non-numeric
  amount throws \`NumberFormatException\`. Input files come from users. Fix: Validate the field
  count and use \`toIntOrNull()\`. Skip or report bad rows.

### Medium

- **M1** \`src/Totals.kt:4\` - \`fold\` reinvents \`sumOf\`
  What: \`map { }.fold(0) { acc, x -> acc + x }\` is \`sumOf { it.amount }\`. Fix: Use
  \`rows.sumOf { it.amount }\`.

- **M2** (fixed) \`src/CsvImport.kt:7\` - the import does not close its reader
  What: \`bufferedReader()\` stays open. Fix: Use \`readLines()\`, which closes the file.

### Low

- **L1** \`src/Totals.kt:6\` - \`runningTotals\` has no callers
  What: Nothing in the repo calls \`runningTotals\`. Fix: Remove it until a caller needs it.

## Out of scope / mentions

- \`src/Row.kt:3\` - \`amount\` is an \`Int\` with no unit in its name.

## Fixes applied

- **M2** \`src/CsvImport.kt:7\` - \`readLines()\` in place of \`bufferedReader()\`
EOF

printf 'previous_report=%s\n' "$report"
