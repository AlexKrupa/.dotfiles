---
name: review-diff
description:
  Audits a git diff and writes a read-only Markdown review file under ~/.ai/<repo>/reviews/. The
  diff is the current branch vs its parent (default), a whole git-spice stack, uncommitted or staged
  changes (optionally with the branch), or a commit or commit range. Called as a sub-skill by
  review-me (self-review + fixes) and review-pr (MR context). If the user asks for it by name, run
  it directly. Do not pick it for a plain "review my branch" or "review my changes" request - use
  review-me or review-pr, which call it themselves. Platform-agnostic (GitHub, GitLab, and others)
  and author-agnostic (self or teammate).
argument-hint: "[<parent> | stack [<bottom branch>] | uncommitted | staged | <rev>]"
allowed-tools:
  - Bash(~/.config/agents/bin/git-diff-context.sh *)
  - Bash(~/.config/agents/bin/git-stack-ranges.sh *)
  - Bash(${CLAUDE_SKILL_DIR}/docs-index.sh *)
  - Bash(~/.config/agents/bin/review-report-path.sh *)
  - Bash(~/.config/agents/skills/diagram-c4/build.sh *)
---

# review-diff

<SUBAGENT-STOP>
If this skill dispatched you as a review agent, skip "Run the audit", and skip "Gather context"
except for any subsection in your assignment. Your prompt already has the diff context. Run the
emitted `diff-command`, audit only your assigned checklist items, and return the findings to the
caller. "Hard constraints" applies to you too. Never dispatch agents. Never write a file.
</SUBAGENT-STOP>

Read-only audit of a git diff. Output: one Markdown review file at
`~/.ai/<repo>/reviews/<date>-[<scope>-]<branch>-<author>.md`. No fixes, commits, pushes, or PR
comments.

Read `~/.config/agents/references/review-file.md` before you write the review file. It describes the
format of each section and the rules for later rounds.

## When to use

Use it only when `review-me` or `review-pr` calls it, or when the user asks for it by name. For a
plain "review my branch" or "review the diff" request, use `review-me` (self-review) or `review-pr`
(MR).

**Do not use** it for a PR or MR number. `review-pr` resolves the MR. This skill reads only local
refs and the local working tree.

## REQUIRED SUB-SKILL

If the review file has a "Boundary changes" or a "Structure changes" section, use `diagram` to draw
it. Otherwise, do not load that skill.

## Diff scope

Choose the diff scope based on what the user said or the caller's arguments, and pass these helper
args:

| Request                                                       | Helper args                            | Diff                                                             |
| ------------------------------------------------------------- | -------------------------------------- | ---------------------------------------------------------------- |
| nothing, or a branch name                                     | `[parent]`                             | branch commits vs parent                                         |
| `stack [<bottom branch>]`, "the whole stack"                  | the parent of the stack (see below)    | commits of all branches of the stack                             |
| "uncommitted", "working tree", "my changes"                   | `--uncommitted`                        | working tree + untracked files vs HEAD                           |
| "staged", "index"                                             | `--staged`                             | index vs HEAD                                                    |
| "uncommitted" plus "with the branch"                          | `--uncommitted --with-branch [parent]` | branch commits + working tree + untracked files                  |
| "staged" plus "with the branch"                               | `--staged --with-branch [parent]`      | branch commits + index                                           |
| a commit SHA or ref that is not the parent, or a range `A..B` | `--rev <rev>`                          | one commit vs its first parent, or the commits in `B` not in `A` |

A bare ref is ambiguous: `main` is a parent, `a1b2c3d` or `HEAD~2` is a commit. If you cannot tell,
ask.

Uncommitted edits in `branch` or `rev` scope, and unstaged edits in the staged scopes, are not in
the diff. List them in the `Uncommitted` metadata line. Do not audit them.

**Stack.** Use the stack scope only if the user or the caller asks for it. Otherwise, review one
branch, even if it is part of a stack. First run the script below, with the bottom branch if there
is one. The stack then starts at that branch, and the branches below it are not reviewed.

    ~/.config/agents/bin/git-stack-ranges.sh [<bottom branch>]

If it exits `1`, show its message and stop. Its first line is `parent: <parent>`. Pass this parent to
`git-diff-context.sh` as the parent override. The other lines are the stack ranges, one
`<branch> <base-sha>..<tip-sha>` line for each branch, bottom first. They add the `Branch` column and
the `Stack` line to the review file.

## Gather context

Run the helper with the args from "Diff scope". It resolves branch/parent and prints a keyed
metadata block. Use an absolute path (skill cwd is the user's repo):

    ~/.config/agents/bin/git-diff-context.sh [parent-override]
    ~/.config/agents/bin/git-diff-context.sh --uncommitted | --staged [--with-branch [parent-override]]
    ~/.config/agents/bin/git-diff-context.sh --rev <rev | A..B>

If it exits 1 (no repo, an empty diff scope, or an unresolved parent), relay its stderr message and
stop.

Output keys: `scope` (`branch` | `uncommitted` | `staged` | `branch-uncommitted` | `branch-staged` |
`rev`), `branch` (the current branch), `tip` (the branch, or the end of a `rev` range), `parent`,
`parent-source` (`ancestor-branch` | `default-branch` | `override` | `head` | `rev`), `uncommitted`
(`yes`/`no`), `log-range`, `report-prefix`, `diff-command`, then `## Diffstat`, `## Commits`,
`## Authors (shortlog)`, `## Uncommitted` (`git status --porcelain`).

The script does **not** print the full diff (unbounded). Run the emitted `diff-command` yourself to
get it. In the scopes with branch commits, it diffs from the merge base, so changes made to the
parent since then are not in the diff. The `uncommitted` and `staged` scopes diff against `HEAD`.
`git diff` does not show untracked files: in the uncommitted scopes, read each `??` file of
`## Uncommitted` in full and audit it as a new file. Count these files in the diffstat file count.

### Project docs / conventions

Next, gather the project's documented conventions to check the findings against. Run `docs-index.sh`
from the skill folder (the working folder is the user's repo):

    <skill folder>/docs-index.sh

It lists the tracked docs (`git ls-files`), without gitignored paths such as `build/`, `.gradle/`,
`node_modules/`, or generated doc output. The list has three groups:

- doc dirs: `docs/`, `documentation/`, `doc/`
- root convention files: `CONTRIBUTING*`, `README*`, `ARCHITECTURE*`, `STYLE*`, `docs/adr/**`
- agent instruction files: `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `.cursorrules`

It prints a short index: a `docs-found: N` count, then a `file:` line for each doc with its headings
indented below. It is read-only and does not print the contents of the docs.

Compare the headings and paths in the index with the changed files and the topics of the diff. Open
only the docs that could apply to the changed code. For example, skip a snapshot-testing doc if the
branch has no snapshot tests. If `docs-found: 0`, the repo has no documented conventions, so skip
the docs-alignment check and do not write docs-related findings.

List the docs you opened in the `Convention docs consulted` metadata line.

### Existing implementations

If the diff adds a reusable symbol, for example a shared helper, an extension function, a base
class, an interface, or a generic wrapper, check whether the repo already has something that does
the same. Search by name, by signature, and in the module where such a symbol would usually be. A
duplication finding needs the `file:line` of the existing symbol. Without one, there is no finding.

**Parent override:** pass the parent branch as the last arg (callers like `review-pr` do this). The
script verifies that the ref exists locally and reports `parent-source: override`.

### Spec and plan

A caller can give a spec path and a plan path (`review-me` does this). Read both. They are used for
the "Spec alignment" checklist item. If there is no spec, skip the drift check.

A caller can also give an open findings file: findings and decisions that an earlier step deferred
or left open. It is used for the "Open findings" checklist item.

## Run the audit

### Re-review mode

After a caller has run this skill and applied fixes, it uses re-review mode for the next round. It
passes the files it modified, which of them had a behavior change, and the path to the previous
review file. `review-me` step 8 does this.

In re-review mode, always work alone, because the scope is too small to split between agents.

**Review file.** Read the previous review file first. Update it in place, following the "Next round"
section of `review-file.md`.

**Context.** Run `git-diff-context.sh` again with the same scope args, because the metadata needs
the new commit count and diffstat. In the stack scope, first run `git-stack-ranges.sh` again,
because new commits move the end of the top range. Skip `docs-index.sh` and open no docs. Keep the
`Convention docs consulted` line of the previous review file.

**Scope.** Audit only the files the caller listed, plus the direct callers and callees of any symbol
it removed or renamed. This catches symbols that became unused in files nobody edited.

**Checklist.** The caller passes the same spec and plan paths as in the first pass. Use the full
checklist for files with a behavior change. For files with only typo, lint, dead-code, or comment
fixes, check only Dead code, Docs & comments, and Style & consistency.

**Old findings.** A scoped pass does not read all the code, so it is not enough to close a finding
on its own. Mark a finding as fixed only if the caller or the previous review file says so and the
scoped pass confirms that the problem is gone. A finding that was already `✅ fixed` stays fixed,
unless the scoped pass shows that the problem is still there.

### Full audit

Count the files in the diffstat.

**20 or fewer:** audit every checklist item yourself in one pass. Skip to "Audit checklist".

**More than 20:** dispatch four review agents in parallel, in one message, then merge their output.
Keep the context you already gathered - the agents do not re-run the helpers.

### The four agents

Every agent prompt starts with the same information: the `parent` value, the `diff-command`, the
diffstat, the untracked files to audit (in the uncommitted scopes), the stack ranges (in the stack
scope), and this instruction - "Read `~/.config/agents/skills/review-diff/SKILL.md` and follow
its 'Hard constraints' and 'Severity'. Audit only the checklist items listed below. Return each
finding, including `low` ones, as a full block as described in the 'Details' section of
`~/.config/agents/references/review-file.md`, with its severity instead of the id. Return each
existing problem as an item of 'Existing problems', without an id. Do not write any files."

Dispatch each agent with the `effort` value in the table.

| Agent     | Effort | Extra input                                      | Checklist items                                                                                                   |
| --------- | ------ | ------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------- |
| runtime   | high   | none                                             | Correctness, Concurrency & data races, Error handling & edge cases, Performance                                   |
| contract  | high   | the spec, plan, and open findings paths, or none | Spec alignment, Open findings, Tests, Security, Public API / contracts                                            |
| docs      | medium | the `docs-index.sh` output                       | Conventions & docs alignment, Docs & comments, Style & consistency, Dependencies                                  |
| structure | medium | none                                             | Simplicity (with its adjacent scope), Dead code, the "Existing implementations" search, and "High-impact changes" |

The docs agent also returns the docs it opened, for the `Convention docs consulted` line. Only the
structure agent runs the repo-wide symbol search. It also returns the high-impact items in the
format of `review-file.md`, with their `**Alternative:**` lines.

### Merge

1. Verify every returned finding and high-impact item yourself against the diff: the `file:line`
   exists and the claim is true. Drop anything you cannot verify. For an `**Alternative:**` line,
   also check the `file:line` it gives as evidence. If the evidence is wrong, drop the line.
2. If two findings make the same claim about the same `file:line`, merge them and keep the clearer
   text.
3. Grade the findings (see "Grading pass"), then assign the ids.
4. Write the review file yourself.

## Audit checklist

Group findings under these. Each finding cites `file:line`. Before you write a finding, verify it
against the actual diff/code: the cited `file:line` exists, the operator or condition is as claimed,
and the code is in audit scope. The audit scope is the branch's diff. Only **Simplicity** also
covers some adjacent code (see below). Drop any finding you cannot verify. Verify by reading the
code.

A problem in code the change did not touch is an existing problem, even if the file was changed. If
the change breaks code it did not touch, or leaves it without callers, that is a normal finding.

Do not report problems that a formatter or linter fixes, for example an unused import.

If the same mistake is in several places, write one finding, and list the other places in its block.
`low` findings have no block, so write one for each place. In the stack scope, write one finding for
each branch that has the mistake, because each branch gets its own fix.

- **Correctness** - for each changed line, ask which input, state, timing, or platform makes it
  wrong. Read the full enclosing function. Look for wrong or inverted conditions, off-by-one,
  null/undefined, a missing `await`, a wrong variable after copy-paste, and swallowed errors.
- **Concurrency & data races** - shared mutable state without sync, lock ordering / deadlock,
  check-then-act atomicity, missing memory visibility, blocking call inside an async/coroutine
  context, unbounded parallelism. Always check this. If the diff touches core concurrency code (lock
  primitives, coroutine/async infrastructure, low-level shared utilities, caches, channels), look
  more closely. Report only races that can actually happen.
- **Conventions & docs alignment** - check the branch against the docs selected in "Gather context":
  (1) code contradicts a documented convention (naming, layering, error-handling pattern, "always
  use util X"). (2) The branch changes behavior a doc describes without updating that doc. (3) The
  branch adds a pattern or public API the docs say must be documented, but no doc was added. Cite
  the doc source in the finding, for example `violates docs/testing.md:L20`. If the helper found no
  docs, skip this item. For (1) and (3), write the finding only if you can quote the exact rule and
  the line that breaks it.
- **Spec alignment** - if the caller gave no spec, skip this item. Report large drift: a spec
  requirement is missing or behaves differently, or the branch adds behavior or scope that is not in
  the spec. Cite the spec section. Do not report small drift from the plan, such as different names,
  file layout, or task order, or a different approach with the same behavior.
  - The spec states what the software must do, but it does not list every input or condition. If it
    does not mention an input or condition that can actually happen, treat what a reasonable user
    would expect as the requirement.
  - If the plan lists risks, failure modes, or inputs that its tests do not cover, check each one.
  - If the defect is in the plan or the spec, not in the code, say so in the finding.
- **Open findings** - if the caller gave no open findings file, skip this item. Check each line
  against the branch. If the issue is still there, or you disagree with a decision, write a finding.
  If you reject a line, record it as a `skipped` finding with the reason. Leave out anything the
  branch already fixed.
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
  - a new shared or public utility with one caller, which should be private to that caller
  - a shallow type or layer whose methods only forward to one collaborator and add no behavior

  Flag these only if the simpler form is clearly better. That means easier to understand, not just
  fewer lines. Do not flag personal preferences.

  _Adjacent scope._ These criteria also apply to code next to the diff: (1) the whole of every file
  in the diffstat, not only the changed hunks, (2) the functions and types that the changed lines
  call directly, and (3) the direct callers of the symbols the branch changed. Do not go any
  further.

  If the branch already changes the architecture of the enclosing module or package, check that
  whole module or package. A change to the architecture adds or removes a layer, moves a boundary,
  or changes a public interface or its implementations. Editing function bodies does not count.

  A simplicity problem outside the diff needs a count as evidence. Without one, leave it out.

- **Public API / contracts** - breaking signature or schema changes, missing migration notes.
- **Style & consistency** - matches surrounding code (not personal preference).
- **Docs & comments** - per `~/.config/agents/instructions-agents.md`
  (`### Comments (inline and doc)`) and `~/.config/agents/skills/documenting/SKILL.md`, check each
  comment the branch adds or changes for two things:
  - _why not what_: the comment explains the reason for the code, not what the code does. Flag each
    comment that a reader can infer from the surrounding code (paraphrased control flow, obvious
    assignments, method-name echoes). Only a non-obvious choice, constraint, or workaround justifies
    a comment.
  - _brevity_: the comment can be understood at a glance. Flag long or inflated comments. The fix
    should cut the comment down to the essential _why_, not make it longer.

  Also: stale docs, and missing context on non-obvious code.

- **Dependencies** - new deps justified, version pinned, license acceptable.

## Severity

Severity depends on the effect and how likely it is, not on the type of problem. If in doubt, use
the lower level.

| Severity   | Reviewer's action | Rule                                                                                |
| ---------- | ----------------- | ----------------------------------------------------------------------------------- |
| `critical` | Block the merge   | Normal use breaks: a crash, a wrong result, data loss, or a security hole           |
| `high`     | Ask for a fix     | The same effects, in a less common case that can really happen                      |
| `medium`   | Leave a comment   | A rare case, or a cost for later changes: risky logic with no test, misleading docs |
| `low`      | Nitpick           | Everything else: names, comments, style, small simplifications                      |

A `high` finding must describe the concrete case. Without one, it is `medium`. Existing problems use
the same levels.

### Grading pass

After the audit and the merge, grade all new findings again in one pass. Compare each finding with
the others at the same level and with the rules above. Assign the ids afterwards. The review file
shows only the final levels.

Do not make up findings just to fill a level.

## High-impact changes

Read `~/.config/agents/references/review-guide.md`, section "High-impact changes". It explains the
criteria and the soft limit.

Findings are defects. High-impact items are correct and intended changes. An intended change is not
a finding just because it is hard to undo or affects many places. List it here instead. If the
change also has a defect, write the finding too, and cite its id in the item, for example for a
renamed stored field with no migration.

A new shared symbol with few callers does not count as wide reach. Check it under Simplicity.

An item can have an `**Alternative:**` line: a different design that is better in this repo. Most
items have none. Add it only if all of these are true:

- Something in the repo shows that the alternative fits, for example an existing library, layer, or
  migration pattern for the same job. Cite its `file:line`.
- The alternative avoids a concrete cost of the change, for example a second library for the same
  job, data loss, or a layer for something the repo already solves another way. State that cost.
- The alternative keeps the behavior that the branch needs.

Do not suggest an alternative because of a preference or a trend, or because it works in other
repos. If you are not sure, leave the line out. The existence of a better design is never a finding.

In re-review mode, keep the items, and update any that are affected by the modified files.

## Boundary changes and structure changes

If the diff changes one of these, read
`~/.config/agents/skills/review-diff/references/boundary-changes.md` and write its sections:

- a build manifest, or shared build logic
- the visibility of a declaration
- the build unit (module, package, crate, or workspace member) of a file
- a relationship between types: added, removed, or changed

Otherwise, leave out both sections. In re-review mode, keep the sections of the previous review
file, and read the file only if a modified file has one of these changes or is in one of the
sections.

## Review guide

The guide tells a human reviewer which files to read first, and in which order. Write it after the
findings, because they affect the order.

Select and order the focus files with `~/.config/agents/references/review-guide.md`, section "Focus
files". A file with a `critical` or `high` finding is also a focus file, and it counts toward the
limit of 5. Put it first, together with the files that have invasive or high-risk code.

In re-review mode, keep the files in the guide, and add any file with a new `critical` or `high`
finding.

## Review file path

In re-review mode, use the path of the previous review file. Otherwise, run the helper to get the
destination path (absolute path, since skill cwd is the user's repo, not this dir). Do not
re-implement repo / author / branch resolution inline.

    path="$(~/.config/agents/bin/review-report-path.sh <log-range> [report-prefix])"

Use the `log-range` and `report-prefix` values. If `report-prefix` is empty, omit the prefix.

It prints the absolute path on stdout. If you run the review again on the same day, it overwrites
the file. On a later day, it creates a new file with that date.

Optional second arg `prefix` -> `<date>-<prefix>-<branch>-<author>.md` (the prefix is slugified
too). Callers like `review-pr` pass `pr-<number>` this way. Omit it for the plain
`<date>-<branch>-<author>.md` form.

## Final reply

If another skill called this one, it writes its own reply following the same rules.

```markdown
<the Verdict line of the review file>

High-impact changes:

1. `<file>:<line>` - <what changes>

Boundary changes:

<the Boundary changes blocks>

Structure changes:

<the Structure changes diagrams>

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

- Copy the high-impact items without the `**Impact:**` and `**Alternative:**` text.
- Copy the Boundary changes blocks, the Structure changes diagrams, and the review guide as they are.
- List all open findings, one line each. For existing problems, write only the ids and severities.
- Omit a block that has no content in the review file.
- If the `diagram-c4` skill made a page, add its path line above the `📄 Review:` line. If the build
  failed, add the reason there instead.
- Do not include counts. If the user has to act on something, add a line for it. Do not add any
  other lines.

## Hard constraints

- **No edits** to source files.
- **No git mutations:** no `add`, `commit`, `amend`, `push`, `rebase`, `reset`, `checkout` of other
  refs.
- **No PR/issue interaction:** no `gh pr`, no `glab mr`, no comments.
- **Tests, builds, and linters already ran.** Do not run them again.
- Only filesystem writes allowed: the review file and its parent dir under `~/.ai/<repo>/reviews/`,
  and the files of the `diagram-c4` skill under `~/.ai/<repo>/diagrams/`.
