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
  - Bash(~/.config/agents/watchd/bin/git-diff-context.sh *)
  - Bash(${CLAUDE_SKILL_DIR}/docs-index.sh *)
  - Bash(~/.config/agents/bin/review-report-path.sh *)
---

# review-diff

<SUBAGENT-STOP>
Dispatched as a review agent by this skill? Skip "Run the audit", and skip "Gather context" except
any subsection your assignment names. Your prompt already has the diff context. Run the emitted
`diff-command`, audit only your assigned checklist items, and return the findings to the caller.
"Hard constraints" applies to you too. Never dispatch agents. Never write a file.
</SUBAGENT-STOP>

Read-only audit of a git diff. Output: one Markdown review file at
`~/.ai/<repo>/reviews/<date>-[<scope>-]<branch>-<author>.md`. No fixes, commits, pushes, or PR
comments.

Read `~/.config/agents/references/review-file.md` before you write the review file. It has the
format of each section and the rules for a next round.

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
the diff. List them in the `Uncommitted` metadata line. Do not audit them.

A caller can give stack ranges: the output of `git-stack-ranges.sh`, one
`<branch> <base-sha>..<tip-sha>` line for each branch of a git-spice stack, bottom first. Then the
scope is the branch scope, with the `parent:` line of that output as the parent override. The stack
ranges do not change the diff. They only add the `Branch` column and the `Stack` line to the review
file.

## Gather context

Run the helper with the args from "Diff scope". It resolves branch/parent and prints a keyed
metadata block. Use an absolute path (skill cwd is the user's repo):

    ~/.config/agents/watchd/bin/git-diff-context.sh [parent-override]
    ~/.config/agents/watchd/bin/git-diff-context.sh --uncommitted | --staged [--with-branch [parent-override]]
    ~/.config/agents/watchd/bin/git-diff-context.sh --rev <rev | A..B>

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
audit it as a new file. Count these files in the diffstat file count.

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

Write the docs that you opened in the `Convention docs consulted` metadata line.

### Existing implementations

If the diff adds a symbol for reuse, for example a shared helper, an extension function, a base
class, an interface, or a generic wrapper, search the repo for the same behavior before you treat it
as new. Search by name, by signature, and in the module that is the usual place for such a symbol. A
duplication finding needs the `file:line` of the existing symbol. No existing symbol, no finding.

**Parent override:** pass the parent branch as the last arg (callers like `review-pr` do this). The
script verifies that the ref exists locally and reports `parent-source: override`.

### Spec and plan

A caller can give a spec path and a plan path (`review-me` does this). Read both. They enable the
"Spec alignment" checklist item. With no spec, do no drift check.

A caller can also give an open findings file: findings and decisions that an earlier step of the
work deferred or left open. It enables the "Open findings" checklist item.

## Run the audit

### Re-review mode

A caller that already ran this skill and applied fixes uses re-review mode for the next round. It
passes the files it modified, which of those got a behavior change, and the previous review file
path. `review-me` step 8 does this.

Re-review mode is always single-agent, because the scope is too small for a fan-out.

**Review file.** Read the previous review file first. Change it in place, at its path, with
`review-file.md`, section "Next round".

**Context.** Still run `git-diff-context.sh` with the same scope args: the metadata needs the new
commit count and diffstat. Skip `docs-index.sh` and open no docs. Keep the
`Convention docs consulted` line of the previous review file.

**Scope.** The named files, plus one hop out: direct callers and callees of any symbol the caller
removed or renamed. Nothing else. One hop catches a symbol that a removed export left unused in a
file that nobody edited.

**Checklist.** The caller gives the same spec and plan paths as in the first pass. Run the full
checklist on a file with a behavior change. On a file with only typo, lint, dead-code, or comment
fixes, run only Dead code, Docs & comments, and Style & consistency.

**Old findings.** A scoped pass did not read all the code, so it cannot clear a finding by itself. A
finding is fixed if the caller or the previous review file says so, and the scoped pass shows that
the problem is gone. A finding that was `✅ fixed` before this round stays fixed, unless the scoped
pass shows that the problem is there.

### Full audit

Count the files in the diffstat.

**20 or fewer:** audit every checklist item yourself in one pass. Skip to "Audit checklist".

**More than 20:** dispatch four review agents in parallel, in one message, then merge their output.
Keep the context you already gathered - the agents do not re-run the helpers.

### The four agents

Every agent prompt has the same preamble: the `parent` value, the `diff-command`, the diffstat, in
the uncommitted scopes the untracked files to audit, the stack ranges if the caller gave them, and
this instruction - "Read `~/.config/agents/skills/review-diff/SKILL.md` and follow its 'Hard
constraints' and 'Severity'. Audit only the checklist items named below. Return each finding, also a
`low` one, as a full block of `~/.config/agents/references/review-file.md`, section 'Details', with
its severity in place of the id. Return each existing problem as an item of 'Existing problems',
with no id. Write no files."

Dispatch each agent with the `effort` value in the table.

| Agent     | Effort | Extra input                                      | Checklist items                                                                                                    |
| --------- | ------ | ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------ |
| runtime   | high   | none                                             | Correctness, Concurrency & data races, Error handling & edge cases, Performance                                    |
| contract  | high   | the spec, plan, and open findings paths, or none | Spec alignment, Open findings, Tests, Security, Public API / contracts                                             |
| docs      | medium | the `docs-index.sh` output                       | Conventions & docs alignment, Docs & comments, Style & consistency, Dependencies                                   |
| structure | medium | none                                             | Simplicity (with its adjacent radius), Dead code, the "Existing implementations" search, and "High-impact changes" |

The docs agent also returns the docs it opened, for the `Convention docs consulted` line. Only the
structure agent runs the repo-wide symbol search. It also returns the high-impact items in the
format of `review-file.md`, with their `**Alternative:**` lines.

### Merge

1. Verify every returned finding and high-impact item yourself against the diff: the `file:line`
   exists and the claim holds. Drop what you cannot verify. For an `**Alternative:**` line, also
   open its evidence `file:line`. If the evidence does not hold, drop the line.
2. Two findings on the same `file:line` with the same claim are one finding. Keep the clearer text.
3. Grade the findings (see "Grading pass"), then assign the ids.
4. Write the review file yourself.

## Audit checklist

Group findings under these. Each finding cites `file:line`. Before you write a finding, verify it
against the actual diff/code: the cited `file:line` exists, the operator or condition is as claimed,
and the code is in audit scope. Audit scope is the branch's diff, plus the adjacent radius that only
**Simplicity** uses (see below). Drop any finding you cannot verify. Verify by reading the code.

A problem in code that the change did not touch is an existing problem, also when the code is in a
changed file. If the change breaks code that it did not touch, or leaves it with no caller, that is
a normal finding.

Do not report a problem that a formatter or a linter fixes, for example an unused import.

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
- **Spec alignment** - if the caller gave no spec, skip this item. Large drift is a finding: a spec
  requirement is missing or behaves differently, or the branch adds behavior or scope that the spec
  does not have. Cite the spec section. Small drift from the plan is not a finding: other names,
  file layout, task order, or a different approach with the same behavior.
  - The spec states what the software must do. It does not list each input or condition. If the spec
    says nothing about an input or condition that can actually happen, the behavior that a
    reasonable user expects is a requirement.
  - If the plan lists risks, failure modes, or inputs that its tests do not cover, check each one.
  - If the defect is in the plan or the spec, not in the code, say so in the finding.
- **Open findings** - if the caller gave no open findings file, skip this item. Check each line
  against the branch. If the issue still holds, or you disagree with a decision, write a finding. A
  line that you reject becomes a `skipped` finding with the reason. Leave out a line that the branch
  already fixed.
- **Error handling & edge cases** - only what can actually happen. Flag overcautious validation too.
- **Tests** - coverage of new behavior, missing edges, brittle assertions, flaky patterns. Also
  excessive mocking (mocking what you own / value objects), and asserting implementation detail over
  behavior.
- **Security** - input validation at trust boundaries, injection, secrets in code, authz checks.
- **Performance** - N+1, accidental quadratics, blocking I/O on hot paths, unbounded allocations.
- **Dead code** - unused exports/vars, unreachable branches, leftover `console.log`/`print`/debug.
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

  A simplicity problem outside the diff needs a count as evidence. No count, no problem.

- **Public API / contracts** - breaking signature or schema changes, missing migration notes.
- **Style & consistency** - matches surrounding code (not personal preference).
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

The severity comes from the effect and how likely it is, not from the type of the problem. In doubt,
use the lower level.

| Severity   | Reviewer's action | Rule                                                                                |
| ---------- | ----------------- | ----------------------------------------------------------------------------------- |
| `critical` | Block the merge   | Normal use breaks: a crash, a wrong result, data loss, or a security hole           |
| `high`     | Ask for a fix     | The same effects, in a less common case that can really happen                      |
| `medium`   | Leave a comment   | A rare case, or a cost for later changes: risky logic with no test, misleading docs |
| `low`      | Nitpick           | Everything else: names, comments, style, small simplifications                      |

The text of a `high` finding gives the concrete case. With no concrete case, the finding is
`medium`. Existing problems use the same levels.

### Grading pass

After the audit and the merge, grade all new findings again in one pass, side by side. Compare each
finding with the others of its level and with the rules above. Assign the ids after this pass. The
review file shows only the final levels.

Do not invent findings to fill a level.

## High-impact changes

Read `~/.config/agents/references/review-guide.md`, section "High-impact changes". It has the
criteria and the soft limit.

Findings are defects. High-impact items are correct and intended changes. An intended change is not
a finding only because it is hard to undo or affects many places. Put it here, not under a severity.
If the change also has a defect, write the finding too, and cite its id in the item, for example for
a renamed stored field with no migration.

A new shared symbol with few callers is not wide reach. Simplicity covers it.

An item can have an `**Alternative:**` line: a different design that is better in this repo. Most
items have none. Write it only when all of these hold:

- The repo shows that the alternative fits, for example an existing library, layer, or migration
  pattern for the same job. Cite its `file:line`.
- The alternative removes a concrete cost of the change, for example a second library for the same
  job, data loss, or a layer that the repo solves another way. State that cost.
- The alternative keeps the behavior that the branch needs.

A preference, a trend, or a design that fits only other repos is not an alternative. If you are not
sure, write no line. A better design is not a defect and never a finding.

In re-review mode, keep the items. If a modified file changes an item, change that item.

## Boundary changes

List the changes to the boundaries between build units. A build unit is what the build tool calls a
module, package, crate, or workspace member. Source directories are not build units. The section has
three groups: dependencies, visibility, and moves. Omit an empty group.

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

In re-review mode, keep the section. If a modified file is a manifest, shared build logic, or a file
with a line in the section, draw the diagram and write the text block again.

## Structure changes

If the diff adds, removes, or changes relationships between types, draw one type-level diagram with
the `diagram` skill. A change only inside function bodies gets no section.

In re-review mode, if a modified file has a type in the diagram, draw the diagram again. Else, keep
it.

## Review guide

The guide tells a human reviewer which files to read first, and in which order. Write it after the
findings, because findings change the order.

Select and order the focus files with `~/.config/agents/references/review-guide.md`, section "Focus
files". A file with a `critical` or `high` finding is also a focus file, and it counts toward the
limit of 5. It goes first, together with the files that have invasive or high-risk code.

In re-review mode, keep the files of the guide. Add each file that has a new `critical` or `high`
finding.

## Review file path

In re-review mode, use the path of the previous review file. Else, run the helper to get the
destination path (absolute path, since skill cwd is the user's repo, not this dir). Do not
re-implement repo / author / branch resolution inline.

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

## Final reply

A caller that invoked this skill writes its own reply with the same rules.

```markdown
<the Verdict line of the review file>

High-impact changes:

1. `<file>:<line>` - <what changes>

Boundary changes:

<the Boundary changes blocks>

Structure changes:

<the Structure changes diagram>

Review guide:

1. `<file>` - `H1`
2. `<file>`

Findings:

- **C1** `<file>:<line>` - <title>
- **H1** `<file>:<line>` - <title>
- **M1** `<file>:<line>` - <title>

Existing problems: `E1` critical, `E2` low

📄 Review: `<path>`
```

- Copy the high-impact items with no `**Impact:**` and `**Alternative:**` text.
- Copy the Boundary changes blocks, the Structure changes diagram, and the review guide as they are.
- List all open findings, one line each. For existing problems, write only the ids and severities.
- Omit a block that has no content in the review file.
- No counts. If the user must act on something, add a line for it. Add no other lines.

## Hard constraints

- **No edits** to source files.
- **No git mutations:** no `add`, `commit`, `amend`, `push`, `rebase`, `reset`, `checkout` of other
  refs.
- **No PR/issue interaction:** no `gh pr`, no `glab mr`, no comments.
- **Tests, builds, and linters already ran.** Do not run them again.
- Only filesystem write allowed: review file and its parent dir under `~/.ai/<repo>/reviews/`.

## Red flags - stop and reconsider

- Running a diff other than the emitted `diff-command`.
- A finding for code that the change did not touch and did not break. That is an existing problem.
- A `critical` or `high` finding because of its type, for example a missing test or a duplicate
  helper, and not because of its effect.
- Reading past one hop, or widening to the module on a branch that only edits function bodies.
- A finding whose only claim is that an intended change is hard to undo or affects many places. That
  is a high-impact item.
- A high-impact item without its evidence, or one for a local, compatible, or easy-to-undo change.
- An `**Alternative:**` line without repo evidence, one that is only a preference, or one on an item
  only to fill the line.
- Writing a finding without verifying its `file:line` and claim against the actual diff. Unverified
  findings are fabrications - drop them.
- Dispatching review agents for a diff of 20 files or fewer, or in re-review mode. Audit it
  yourself.
- A re-review that drops a finding of the previous review file, or changes its id or severity.
- Letting a review agent write the review file, or dispatch its own agents.
- Copying a returned finding into the review file without verifying it against the diff.
- Touching any file other than the review file.
- A Boundary changes line for an import, a version change, a new declaration, test code, or a move
  inside one build unit.
- Recommending an inline/simplification that loses clarity or reuse - simpler must be clearer, not
  just fewer lines.
