---
name: review-diff
description:
  Audits a git diff and writes a read-only Markdown review file under ~/.ai/<repo>/reviews/. The
  diff is the current branch vs its parent (default), uncommitted or staged changes (optionally with
  the branch), or a commit or commit range. Called as a sub-skill by review-me (self-review + fixes)
  and review-pr (MR context). If the user names it, run it directly. Do not pick it for a plain
  "review my branch" or "review my changes" request - use review-me or review-pr, which call
  it themselves. Platform-agnostic (GitHub, GitLab, and others) and author-agnostic (self or
  teammate).
allowed-tools:
  - Bash(~/.config/agents/bin/git-diff-context.sh *)
  - Bash(${CLAUDE_SKILL_DIR}/docs-index.sh *)
  - Bash(~/.config/agents/bin/review-report-path.sh *)
---

# review-diff

<SUBAGENT-STOP>
Dispatched as a review agent by this skill? Skip "Run the audit", and skip "Gather context" except
any subsection your assignment names. Your prompt already has the diff context. Run the emitted
`diff-command`, audit only your assigned checklist items, and return the findings to the caller.
Never dispatch agents. Never write a file.
</SUBAGENT-STOP>

Read-only audit of a git diff. Output: one Markdown review file at
`~/.ai/<repo>/reviews/<date>-[<scope>-]<branch>-<author>.md`. No fixes, commits, pushes, or PR
comments.

## When to use

It runs only when `review-me` or `review-pr` call it, or when the user names it. A plain "review my
branch" or "review the diff" request goes to `review-me` (self-review) or `review-pr` (MR).

**Do not use** for a PR or MR number - `review-pr` resolves the MR. This skill reads only local refs
and the local working tree.

## REQUIRED SUB-SKILL

If the review file has a "Boundary changes" or a "Structure changes" section, use `diagram` to draw
its diagram. Else, do not load it.

## Diff scope

Select the diff scope from the user's words or the caller's arguments. Pass the helper args below.

| Request                                                       | Helper args                            | Diff                                                             |
| ------------------------------------------------------------- | -------------------------------------- | ---------------------------------------------------------------- |
| nothing, or a branch name                                     | `[parent]`                             | branch commits vs parent                                         |
| "uncommitted", "working tree", "my changes"                   | `--uncommitted`                        | working tree + untracked files vs HEAD                           |
| "staged", "index"                                             | `--staged`                             | index vs HEAD                                                    |
| "uncommitted" plus "with the branch"                          | `--uncommitted --with-branch [parent]` | branch commits + working tree + untracked files                  |
| "staged" plus "with the branch"                               | `--staged --with-branch [parent]`      | branch commits + index                                           |
| a commit SHA or ref that is not the parent, or a range `A..B` | `--rev <rev>`                          | one commit vs its first parent, or the commits in `B` not in `A` |

A bare ref is ambiguous: `main` is a parent, `a1b2c3d` or `HEAD~2` is a commit. If you cannot tell,
ask.

Uncommitted edits in `branch` or `rev` scope, and unstaged edits in the staged scopes, are not in
the diff. Mention them in the header. Do not audit them.

A caller can give stack ranges: the output of `git-stack-ranges.sh`, one
`<branch> <base-sha>..<tip-sha>` line for each branch of a git-spice stack, bottom first. Then the
scope is the branch scope, with the `parent:` line of that output as the parent override. The stack
ranges do not change the diff. They only add the `Stack:` and `Branch:` lines of the review file.

## Gather context

Run the helper with the args from "Diff scope". It resolves branch/parent and prints a keyed
metadata block. Use an absolute path (skill cwd is the user's repo):

    ~/.config/agents/bin/git-diff-context.sh [parent-override]
    ~/.config/agents/bin/git-diff-context.sh --uncommitted | --staged [--with-branch [parent-override]]
    ~/.config/agents/bin/git-diff-context.sh --rev <rev | A..B>

Before any diff, it runs cheap guards in fail-fast order: repo, branch name, parent detection, empty
diff, `git status`, diffstat, commit log, author shortlog. It aborts with exit 1 and a stderr
message in three cases: no repo, an empty diff scope, or an unresolved parent. Then relay that
message and stop.

Parent detection (`branch` and the `branch-*` scopes, no override arg): the immediate stack parent
is the git-spice base of the current branch. If git-spice does not track it, the parent is the
nearest local branch that is a strict ancestor of HEAD. If that branch is mainline
(`main`/`master`/`develop` or a remote default branch), the script anchors on its remote-tracking
ref from the last fetch, for example `origin/main`, with no fetch. Thus a stale local mainline adds
no commits of other people to the diff. With no remote-tracking ref, it uses the local mainline ref.
An intermediate stack parent stays anchored on its local tip, because its split point is your local
tip.

Output keys: `scope` (`branch` | `uncommitted` | `staged` | `branch-uncommitted` | `branch-staged` |
`rev`), `branch` (the current branch), `tip` (the branch, or the end of a `rev` range), `parent`,
`parent-source` (`ancestor-branch` | `default-branch` | `override` | `head` | `rev`), `uncommitted`
(`yes`/`no`), `log-range`, `report-prefix`, `diff-command`, then `## Diffstat`, `## Commits`,
`## Authors (shortlog)`, `## Uncommitted` (`git status --porcelain`).

The script does **not** print the full diff (unbounded). Run the emitted `diff-command` yourself to
get it. In the scopes with branch commits, it diffs from the merge base, which keeps parent drift
out of the diff. The `uncommitted` and `staged` scopes diff against `HEAD`. `git diff` does not show
untracked files: in the uncommitted scopes, read each `??` file of `## Uncommitted` in full and
audit it as a new file. Count these files in the diffstat file count. Put `parent` and
`parent-source` in the review file header: the reader needs the anchor of the diff.

### Project docs / conventions

Then gather the project's documented conventions, to check findings against them. Run
`docs-index.sh` of the skill folder (the working folder is the user's repo):

    <skill folder>/docs-index.sh

It lists the tracked docs (`git ls-files`), with no gitignored paths such as `build/`, `.gradle/`,
`node_modules/`, or generated doc output. The list has three groups:

- doc dirs: `docs/`, `documentation/`, `doc/`
- root convention files: `CONTRIBUTING*`, `README*`, `ARCHITECTURE*`, `STYLE*`, `docs/adr/**`
- agent instruction files: `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `.cursorrules`

It prints a cheap index: a `docs-found: N` count, then a `file:` line for each doc, with its
headings indented below. It reads no file bodies and is read-only.

Then match the index headings and paths against the changed files and the topics of the diff. Open
in full only the docs that can apply to the changed code. For example, a branch with no snapshot
tests does not need a snapshot-testing doc. If `docs-found: 0`, the repo has no discoverable
conventions: skip the docs-alignment check and write no docs-related findings.

Write the docs that you opened in the required `Convention docs consulted:` header line (see "Review
file structure"). With `docs-found: 0`, write `none found`.

### Existing implementations

If the diff adds a symbol for reuse, for example a shared helper, an extension function, a base
class, an interface, or a generic wrapper, search the repo for the same behavior before you treat it
as new. Search by name, by signature, and in the module that is the usual place for such a symbol. A
duplication finding needs the `file:line` of the existing symbol. No existing symbol, no finding.

**Parent override:** pass the parent branch as the last arg (callers like `review-pr` do this). The
script verifies that the ref exists locally and reports `parent-source: override`.

### Spec and plan

A caller can give a spec path and a plan path (`review-me` does this). Read both. They enable the
"Spec alignment" checklist item. With no spec, do no drift check, and write `none` in the `Spec:`
header line.

A caller can also give an open findings file: findings and decisions that an earlier step of the
work deferred or left open. It enables the "Open findings" checklist item.

## Run the audit

### Re-review mode

A caller that already ran this skill, applied fixes, and wants a fresh review file uses re-review
mode. It passes the files it modified, which of those got a behavior change, and the previous review
file path. `review-me` step 8 does this.

Re-review mode is always single-agent, because the scope is too small for a fan-out.

**Read the previous review file first.** A same-day re-run writes to the same path. A write before
the read destroys the findings that you must keep.

**Context.** Still run `git-diff-context.sh` with the same scope args - the header needs the
post-fixup commit count and diffstat. Skip `docs-index.sh` and open no docs. Copy the previous
review file's `Convention docs consulted:` line as is.

**Scope.** The named files, plus one hop out: direct callers and callees of any symbol the caller
removed or renamed. Nothing else. One hop catches a symbol that a removed export left unused in a
file that nobody edited.

**Checklist.** The caller gives the same spec and plan paths as in the first pass. Run the full
checklist on a file with a behavior change. On a file with only typo, lint, dead-code, or comment
fixes, run only Dead code, Docs & comments, and Style & consistency.

**Keep old findings.** Copy every finding from the previous review file into the new one - text,
severity, and **id** unchanged. A scoped pass did not read that code and cannot clear it. Give new
findings the next free ordinal in their severity section. Never renumber a copied id: the caller
already told the user "`H2` unresolved", and a renumbered id points somewhere else. A dropped copied
finding is a silent regression, because the caller reads the new review file as complete. If the
previous review file has a `## Fixes applied` section (written by `review-me`), copy it as is.

**Mark fixed findings.** A finding is fixed if the `## Fixes applied` section or the caller names
its id, and the scoped pass shows that the problem is gone. Add `(fixed)` after its id, e.g.
`- **M1** (fixed) \`Totals.kt:4\` - fold reinvents sumOf`. Keep its text. If the fix is not
complete, do not mark the finding. Add a line with what is left to its What text. A finding that the
previous review file marked stays marked.

### Full audit

Count the files in the diffstat.

**20 or fewer:** audit every checklist item yourself in one pass. Skip to "Audit checklist".

**More than 20:** dispatch four review agents in parallel, in one message, then merge their output.
Keep the context you already gathered - the agents do not re-run the helpers.

### The four agents

Every agent prompt has the same preamble: the `parent` value, the `diff-command`, the diffstat, in
the uncommitted scopes the untracked files to audit, the stack ranges if the caller gave them, and
this instruction - "Read `~/.config/agents/skills/review-diff/SKILL.md`. Audit only the checklist
items named below. Return each finding in the review file bullet format with its severity. No ids.
Write no files."

Dispatch each agent with the `effort` value in the table.

| Agent     | Effort | Extra input                                      | Checklist items                                                                                                    |
| --------- | ------ | ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------ |
| runtime   | high   | none                                             | Correctness, Concurrency & data races, Error handling & edge cases, Performance                                    |
| contract  | high   | the spec, plan, and open findings paths, or none | Spec alignment, Open findings, Tests, Security, Public API / contracts                                             |
| docs      | medium | the `docs-index.sh` output                       | Conventions & docs alignment, Docs & comments, Style & consistency, Dependencies                                   |
| structure | medium | none                                             | Simplicity (with its adjacent radius), Dead code, the "Existing implementations" search, and "High-impact changes" |

The docs agent also returns the docs it opened, for the `Convention docs consulted:` header line.
Only the structure agent runs the repo-wide symbol search. It also returns the high-impact items in
the review file item format, with their `Alternative:` lines.

### Merge

1. Verify every returned finding and high-impact item yourself against the diff: the `file:line`
   exists and the claim holds. Drop what you cannot verify. For an `Alternative:` line, also open
   its evidence `file:line`. If the evidence does not hold, drop the line.
2. Two findings on the same `file:line` with the same claim are one finding. Keep the higher
   severity and the clearer text.
3. Assign ids after dedup, per "Review file structure".
4. Write the review file yourself.

## Audit checklist

Group findings under these. Each finding cites `file:line`. Before you write a finding, verify it
against the actual diff/code: the cited `file:line` exists, the operator or condition is as claimed,
and the code is in audit scope. Audit scope is the branch's diff, plus the adjacent radius that only
**Simplicity** uses (see below). Code outside audit scope goes to "Out of scope". Drop any finding
you cannot verify. Verify by reading the code. Run tests, lints, or builds only to test a specific
suspicion.

- **Correctness** - off-by-one, wrong conditions, null/undefined, wrong operator (`<` vs `<=`).
- **Concurrency & data races** - shared mutable state without sync, lock ordering / deadlock,
  check-then-act atomicity, missing memory visibility, blocking call inside an async/coroutine
  context, unbounded parallelism. Always checked. If the diff touches core concurrency code (lock
  primitives, coroutine/async infrastructure, low-level shared utilities, caches, channels), go
  deeper. Only races that can actually happen.
- **Conventions & docs alignment** - check the branch against the docs selected in "Gather context":
  (1) code contradicts a documented convention (naming, layering, error-handling pattern, "always
  use util X"). (2) The branch changes behavior a doc describes without updating that doc. (3) The
  branch adds a pattern or public API the docs say must be documented, but no doc was added. Cite
  the doc source in the finding, for example `violates docs/testing.md:L20`. If the helper found no
  docs, skip this item. Never invent a convention the docs do not state.
- **Spec alignment** - if the caller gave no spec, skip this item. Large drift is a `high` finding:
  a spec requirement is missing or behaves differently, or the branch adds behavior or scope that
  the spec does not have. Cite the spec section. Small drift from the plan is not a finding: other
  names, file layout, task order, or a different approach with the same behavior. Write at most one
  line about it under "Out of scope / mentions".
  - The spec states what the software must do. It does not list each input or condition. If the spec
    says nothing about an input or condition that can actually happen, the behavior that a
    reasonable user expects is a requirement. Grade the finding by its effect on that user.
  - If the plan lists risks, failure modes, or inputs that its tests do not cover, check each one.
  - If the defect is in the plan or the spec, not in the code, say so in the finding.
- **Open findings** - if the caller gave no open findings file, skip this item. Check each line
  against the branch. If the issue still holds, or you disagree with a decision, write a finding
  with the severity of its effect. Put each line that you reject, or that the branch already fixed,
  under "Out of scope / mentions", with one reason.
- **Error handling & edge cases** - only what can actually happen. Flag overcautious validation too.
- **Tests** - coverage of new behavior, missing edges, brittle assertions, flaky patterns. Also
  excessive mocking (mocking what you own / value objects), and asserting implementation detail over
  behavior.
- **Security** - input validation at trust boundaries, injection, secrets in code, authz checks.
- **Performance** - N+1, accidental quadratics, blocking I/O on hot paths, unbounded allocations.
- **Dead code** - unused imports/exports/vars, unreachable branches, leftover
  `console.log`/`print`/debug.
- **Simplicity** - avoidable complexity in code that works (YAGNI):
  - single-use methods, vars, or consts that are clearer inlined
  - wrappers, indirection, or file splits with one caller
  - a single-impl interface in the same module. Cross-module `api`/`impl` splits can be fine.
  - speculative params, config, or hooks for futures that do not exist
  - flag-argument functions
  - deep nesting that collapses to guard clauses
  - a new copy of stdlib or of an existing util. Cite the `file:line` of the existing symbol. No
    citation, no finding.
  - a new shared or public utility with one caller, which belongs private to that caller
  - a shallow type or layer whose methods only forward to one collaborator and add no behavior

  If the simpler form is clearly better, flag it. Do not flag a preference.

  _Adjacent scope._ These criteria also apply one hop out from the diff. In scope: (1) the whole
  body of every file in the diffstat, not only the changed hunks. (2) Direct callees - the functions
  and types the changed lines call. (3) Direct callers of the symbols the branch changed. Stop
  there. A callee of a callee is out.

  If the branch already changes the architecture of the enclosing module or package, widen to that
  module or package. A change to the architecture adds or removes a layer, moves a boundary, or
  changes a public interface or its implementations. A branch that only edits function bodies stays
  at one hop.

  A finding outside the diff gets the `(adjacent)` suffix in its title. Its maximum severity is
  `medium`. It states a count as evidence: callers, implementations, or forwarding methods. No
  count, no finding.

- **Public API / contracts** - breaking signature or schema changes, missing migration notes.
- **Style & consistency** - matches surrounding code (not personal preference, not lint-fixable
  trivia unless it breaks CI).
- **Docs & comments** - per `~/.config/agents/instructions-agents.md`
  (`### Comments (inline and doc)`) and `~/.config/agents/skills/documenting/SKILL.md`, scrutinize
  each comment the branch adds or changes on two axes:
  - _why not what_: the comment explains the reason for the code, not what the code does. Flag each
    comment that a reader can infer from the surrounding code (paraphrased control flow, obvious
    assignments, method-name echoes). Only a non-obvious choice, constraint, or workaround justifies
    a comment.
  - _brevity_: the comment is short enough to grasp at a glance - no wall-of-text, no inflated
    language. Flag verbose comments a human must read through. The fix cuts to the essential _why_,
    it does not expand.

  Also: stale docs, and missing context on non-obvious code.

- **Dependencies** - new deps justified, version pinned, license acceptable.

## Severity

- `critical` - must fix before merge: bugs, security holes, broken tests, data loss risk.
- `high` - fix it: likely bug, missing test for new behavior, perf regression, breaking change
  without migration.
- `medium` - worth fixing: small bug in unlikely edge case, mild duplication, unclear naming on a
  public symbol.
- `low` - optional polish.

An `(adjacent)` finding is capped at `medium`. Code the branch did not introduce cannot block a
merge.

Empty buckets are fine. Do not invent findings to fill them.

## High-impact changes

Read `~/.config/agents/references/review-guide.md`, section "High-impact changes". It has the
criteria and the soft limit.

Findings are defects. High-impact items are correct and intended changes. An intended change is not
a finding only because it is hard to undo or affects many places. Put it here, not under a severity.
If the change also has a defect, write the finding too, and cite its id in the item, for example for
a renamed stored field with no migration.

A new shared symbol with few callers is not wide reach. Simplicity covers it.

An item can have an `Alternative:` line: a different design that is better in this repo. Most items
have none. Write it only when all of these hold:

- The repo shows that the alternative fits, for example an existing library, layer, or migration
  pattern for the same job. Cite its `file:line`.
- The alternative removes a concrete cost of the change, for example a second library for the same
  job, data loss, or a layer that the repo solves another way. State that cost.
- The alternative keeps the behavior that the branch needs.

A preference, a trend, or a design that fits only other repos is not an alternative. If you are not
sure, write no line. A better design is not a defect and never a finding.

If the diff has no item, omit the section.

In re-review mode, copy the previous review file's items. If a modified file changes an item, change
that item.

## Boundary changes

List the changes to the boundaries between build units. A build unit is what the build tool calls a
module, package, crate, or workspace member. Source directories are not build units. The section has
three groups: dependencies, visibility, and moves. Omit an empty group. If all three are empty, omit
the section.

### Dependencies

1. Find the build units and their manifests, for example `settings.gradle.kts` and
   `build.gradle.kts`, `package.json` workspaces, `Cargo.toml`, `go.mod`, `pyproject.toml`, or
   `pom.xml`.
2. Compare the manifests at the parent and at the tip (`git show <parent>:<path>`). Also compare
   shared build logic that adds a dependency to many units, for example a convention plugin or a
   shared build script. Each unit that uses that logic gets the dependency.
3. Draw one edge for each added or removed dependency, and one node for each added or removed unit.
   The edge label is the dependency scope of the manifest, for example `api` or `devDependencies`.
   If the diff adds an external library to a unit or removes it from a unit, draw an edge for it. A
   version change is not a dependency change.

Dependencies come from the manifests, not from imports. When the imports do not agree with a
manifest (an unused or a missing dependency), list the manifest dependency and write a finding.

- An edge from A to B means that A depends on B.
- Use the unit names from the manifests.
- When shared build logic gives the same dependency to many units, draw one edge for each unit. The
  label names the logic: `+ implementation (shop.feature plugin)`.

### Visibility

Write one line for each declaration that exists at the parent and at the tip and changes its
visibility, also to make it visible to tests, for example `private` to `internal`. Use the words of
the language: a modifier (`internal`, `pub(crate)`), a Go name that changes case, or an entry in the
npm `exports` field. A new declaration is not a visibility change. Test code is not in the list.

If more code can use the declaration, add `(wider)`. If less code can use it, add `(narrower)`.

### Moves

Find the files that move to a different build unit with
`git diff -M --name-status <parent>...<tip>`. A move inside one unit is not in the list.

If more units depend on the new unit than on the old unit, add `(wider)`. If fewer units depend on
it, add `(narrower)`. If the direction is not clear, add no tag.

### Format

Two blocks. Omit an empty block.

1. The Mermaid block of the `diagram` skill for "Dependencies".
2. One text code block for "Visibility" and "Moves". In each group, added lines go first, then
   removed lines.

```mermaid
flowchart LR
  checkout[":feature:checkout"] -->|"+ api"| payments["+ :core:payments"]:::added
  payments -->|"+ implementation"| network[":core:network"]
  checkout -.->|"- implementation"| legacy["- :core:legacy"]:::removed
  classDef added stroke:#2da44e,stroke-width:2px
  classDef removed stroke:#cf222e,stroke-width:2px
  linkStyle 0,1 stroke:#2da44e,stroke-width:2px
  linkStyle 2 stroke:#cf222e,stroke-width:2px
```

```
Visibility:
PaymentApi.charge (:core:payments): internal -> public (wider)
CartStore (:feature:cart): public -> internal (narrower)

Moves:
PaymentMapper.kt: :feature:checkout -> :core:payments (wider)
```

Names and scopes only: no versions, no signatures, no finding ids.

In re-review mode, copy the previous review file's section. If a modified file is a manifest, shared
build logic, or a file with a line in the section, draw the diagram and write the text block again.

## Structure changes

If the diff adds, removes, or changes relationships between types, draw one type-level diagram with
the `diagram` skill. A change only inside function bodies gets no section.

In re-review mode, if a modified file has a type in the diagram, draw the diagram again. Else, copy
it.

## Review guide

The guide tells a human reviewer which files to read first, and in which order. Write it after the
findings, because findings change the order.

Select and order the focus files with `~/.config/agents/references/review-guide.md`, section "Focus
files". A file with a `critical` or `high` finding is also a focus file, and it counts toward the
limit of 5. It goes first, together with the files that have invasive or high-risk code.

For a simple change, the guide is one line: `Simple change - no file needs special focus.`

In re-review mode, copy the previous review file's guide. Remove the ids of the fixed findings.

## Review file

Run the helper to get the destination path (absolute path, since skill cwd is the user's repo, not
this dir). Do not re-implement repo / author / branch resolution inline.

    path="$(~/.config/agents/bin/review-report-path.sh <log-range> [report-prefix])"

Use the `log-range` and `report-prefix` values. If `report-prefix` is empty, omit the prefix.

The helper does these steps:

- It finds the main-repo name with `--git-common-dir`, which is the same for each worktree.
- It slugifies names, with diacritic transliteration: `Józef Mąka` -> `jozef-maka`.
- It flattens `/` to `-` in the branch name.
- It finds the majority author. If the range has no commits, the author is the current git user.
- It adds a leading `<date>` prefix: today, ISO.
- It runs `mkdir -p` on the parent.

It prints the absolute path on stdout. A cross-day re-run gets a new dated file. A same-day re-run
gets the same path and overwrites the file.

Optional second arg `prefix` -> `<date>-<prefix>-<branch>-<author>.md` (the prefix is slugified
too). Callers like `review-pr` pass `pr-<number>` this way. Omit it for the plain
`<date>-<branch>-<author>.md` form.

Do **not** substitute `git rev-parse --show-toplevel` - that returns the worktree root and breaks
the main-repo grouping convention.

## Review file structure (BLUF)

````markdown
# Review: <tip> (vs <parent>)

**TLDR:** <1-2 sentence verdict - merge / fix-then-merge / major rework, plus the single biggest
risk, naming that risk's finding id, e.g. `C1`.>

**Counts:** <N> critical, <N> high, <N> medium, <N> low

---

- Author: <name>
- Scope: <branch | uncommitted | staged | branch + uncommitted | branch + staged | commits
  <log-range>>
- Base: <parent> (<parent-source>)
- Commits: <n> Files: <n> +<add>/-<del>
- Uncommitted: <no | yes - file1, file2>
- Generated: <ISO date>
- Convention docs consulted: <comma-separated paths | none found>
- Spec: <spec path | none, no drift check>
- Stack: <branch>, <branch>, ... (bottom first)

## High-impact changes

1. `<file>:<line>` - <what changes> Impact: <why it is hard to undo or how far it reaches, with the
   evidence, plus finding ids> Alternative: <optional: the design, the cost it removes, and its
   `file:line` evidence>

## Boundary changes

```mermaid
<the Dependencies diagram>
```
````

```
<the Visibility and Moves groups>
```

## Structure changes

```mermaid
<the type-level diagram>
```

## Review guide

1. `<file>` - <why to read it, plus finding ids, e.g. "new retry logic, has `H1`">
2. `<file>` - <why>

Then: <one line for the other files, e.g. "tests for the above, 3 renames, DI wiring">

## Findings

Each finding has an id: severity letter (`C` critical, `H` high, `M` medium, `L` low) + ordinal
within its section, e.g. `C1`, `H2`. Ordinals reset per section. An omitted section does not shift
later letters (High always starts at `H1`). Callers cite these ids.

Conventions & docs findings cite the doc they derive from inline, e.g.
`(violates docs/testing.md:L20)` appended to the What/Fix text.

In re-review mode, a fixed finding has `(fixed)` after its id (see "Re-review mode").

Simplicity findings outside the diff take the `(adjacent)` suffix in the title and sit in the
`medium` or `low` section, e.g. `**M1** \`Repo.kt:88\` - single-impl interface (adjacent)`.

### Critical

- **C1** `<file>:<line>` - <short title> What: <1-2 sentences> Fix: <prose, or ≤3-line snippet>
  Branch: <branch>

### High

- **H1** `<file>:<line>` - <short title> What: ... Fix: ...

### Medium

- **M1** `<file>:<line>` - <short title>

### Low

- **L1** `<file>:<line>` - <short title>

## Out of scope / mentions

Pre-existing issues noticed but not introduced by this branch - mention, do not fix.

````

The `Stack:` header line and the `Branch:` finding line are only for stack ranges. Without them,
omit both lines. The branch of a finding is the branch whose range has the commit that `git blame`
shows for the lines of the finding. A finding about missing code takes the branch of its plan
task. If no plan task matches, it takes the top branch.

Omit each section with no items: High-impact changes, Boundary changes, Structure changes, or a
severity section. Reference `file:line`, do not paste surrounding context.
If the prose is not clear, add a snippet.

## Final reply

A caller that invoked this skill writes its own reply with the same rules.

```markdown
<the review file's TLDR>

High-impact changes:
1. `<file>:<line>` - <what changes>

Boundary changes:
```mermaid
<the review file's Dependencies diagram>
````

```
<the review file's Visibility and Moves groups>
```

Structure changes:

```mermaid
<the review file's type-level diagram>
```

Review guide:

1. `<file>` - <why>
2. `<file>` - <why>

- **C1** `<file>:<line>` - <short title>
- **H1** `<file>:<line>` - <short title>
- **M1** `<file>:<line>` - <short title>
- **L1** `<file>:<line>` - <short title>

📄 Review: `<path>`

```

- Copy the high-impact items, without their `Impact:` lines. If the review file has no items, omit
  the block.
- Copy the Boundary changes blocks and the Structure changes diagram as they are. If the review file
  has no section or no block, omit it.
- Copy the guide's numbered list, or its one-line simple-change form. Omit the `Then:` line.
- List all findings, one line each.
- No counts. If the user must act on something, add a line for it. Add no other lines.

## Hard constraints

- **No edits** to source files.
- **No git mutations:** no `add`, `commit`, `amend`, `push`, `rebase`, `reset`, `checkout` of other
  refs.
- **No PR/issue interaction:** no `gh pr`, no `glab mr`, no comments.
- Only filesystem write allowed: review file and its parent dir under `~/.ai/<repo>/reviews/`.

## Red flags - stop and reconsider

- Running a diff other than the emitted `diff-command`.
- Flagging code outside audit scope under a severity bucket. Only Simplicity's adjacent radius
  reaches outside the diff. Everything else belongs in "Out of scope".
- An `(adjacent)` finding above `medium`, or one without its count as evidence.
- Reading past one hop, or widening to the module on a branch that only edits function bodies.
- Long code blocks in the review file. Keep it scannable - TLDR + Counts come first.
- Filling buckets with manufactured findings.
- A finding whose only claim is that an intended change is hard to undo or affects many places.
  That is a high-impact item.
- A high-impact item without its evidence, or one for a local, compatible, or easy-to-undo change.
- An `Alternative:` line without repo evidence, one that is only a preference, or one on an item
  only to fill the line.
- Writing a finding without verifying its `file:line` and claim against the actual diff. Unverified
  findings are fabrications - drop them.
- Dispatching review agents for a diff of 20 files or fewer, or in re-review mode. Audit it
  yourself.
- Writing a re-review file without the previous review file's unresolved findings copied into it, or
  renumbering a copied id.
- Letting a review agent write the review file, or dispatch its own agents.
- Copying a returned finding into the review file without verifying it against the diff.
- Touching any file other than the review file.
- A Boundary changes line for an import, a version change, a new declaration, test code, or a move
  inside one build unit.
- Recommending an inline/simplification that loses clarity or reuse - simpler must be clearer, not
  just fewer lines.
```
