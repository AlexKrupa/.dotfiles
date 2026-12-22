# Review file format

The format of the review files that `review-diff`, `review-me`, `review-pr`, and the review watch
write.

## Example

````markdown
# Review: feat/watch (vs origin/main)

**Verdict:** Fix - `H1`

**Open:** 1 high, 1 medium, 1 low. **Resolved:** 2.

## Findings

| Id  | Status     | Finding                                 | Where                      |
| --- | ---------- | --------------------------------------- | -------------------------- |
| H1  | 👀 open    | "Stop watch" leaves the review watch on | `watchd/src/server.rs:135` |
| M1  | ✅ fixed   | No test for the takeover rule           | `watchd/src/start.rs:29`   |
| M2  | 👀 open    | Key rule exists in two places           | `watchd/src/key.rs:64`     |
| L1  | 💤 skipped | Unreachable `Role::Hub` arm             | `watchd/src/start.rs:55`   |
| L2  | 👀 open    | Vague name `flags`                      | `watchd/src/work.rs:12`    |

## Details

### H1 - "Stop watch" leaves the review watch on

`watchd/src/server.rs:135`

You say "stop watch" in a review worktree. The command reports success, but the review watch keeps
running. `unwatch` looks only for an author watch.

```diff
- store.unwatch(author_key)
+ for key in session.watches_in(worktree) { store.unwatch(key) }
```

**Fix:** `unwatch` ends all watches of the session in this worktree.

**Decide:** end them all, or exit 1 when no watch matched?

### M2 - Key rule exists in two places

`watchd/src/key.rs:64`

`key.rs` and `store.rs:18` both build the review key. A change to one of them gives a watch that
`unwatch` cannot find.

**Fix:** `store.rs` calls `review_key()`.

### L1 - Unreachable `Role::Hub` arm

`watchd/src/start.rs:55`

**Skipped:** the match needs the arm to be exhaustive.

## High-impact changes

1. `watchd/src/store.rs:40` - The watch key gets the PR number.

   **Impact:** the daemon cannot read the keys that are on disk (`store.rs:52`). See `H1`.

   **Alternative:** a version field, as in `watchd/src/events.rs:12`. It keeps the old keys.

## Review guide

1. `watchd/src/server.rs` - `H1`
2. `watchd/src/worktrees.rs`

## Existing problems

- **E1** critical - `src/db/UserRepo.kt:42`

  The search query contains raw user input, so a user can read other accounts.

## Metadata

- Scope: branch
- Base: origin/main (default-branch)
- Commits: 3 Files: 9 +120/-14
- Uncommitted: no
- Convention docs consulted: README.md
- Spec: none, no drift check
- Round 1: 99145d9, 4 findings
- Round 2: a1b2c3d, fixed `M1`, skipped `L1`, new `L2`
````

## Rules for all sections

- Section order: verdict and counts, Context (`review-pr`), Findings, Details, Discussions
  (`review-pr`), High-impact changes, Boundary changes, Structure changes, Review guide, Existing
  problems, Metadata. Leave out a section with no content, except Findings.
- Each fact is in one section. Other sections cite only the id.
- A blank line separates headings, paragraphs, visuals, and list items longer than one line. A
  paragraph has at most 2 sentences, and the problem of a finding at most 3.
- The file has no notes such as "checked, is correct", and no small differences from the plan.

## Verdict and counts

The first match applies:

- `Rework`: the approach is wrong, so single fixes do not help.
- `Fix`: a `critical` or `high` finding is open.
- `Merge`: all other cases, also with open `medium` or `low` findings.

`Rework` and `Fix` have the ids of the findings that cause them, with no description. `Merge` has no
ids: `**Verdict:** Merge`.

The counts line has the open findings of each severity that has one, worst first. `Resolved` is the
number of `fixed` and `skipped` findings. With no open finding, the line is
`**Open:** none. **Resolved:** 2.`

## Findings

One table, sorted by severity, then by ordinal. With no findings, write `No findings.` in place of
the table.

- **Id**: `C` critical, `H` high, `M` medium, or `L` low, and an ordinal for each severity that
  starts at 1. An id and its severity never change.
- **Status**: `👀 open`, `✅ fixed`, or `💤 skipped` (the user or the review declined it).
- **Finding**: a title of at most 10 words.
- **Where**: the full path and the line.

With stack ranges, add a `Branch` column before `Where`. The branch of a finding is the branch whose
range has the commit that `git blame` shows for its lines. A finding about missing code takes the
branch of its plan task, or else the top branch.

## Details

A block for each finding with these statuses, in the order of the table:

- `open`: the full block. An open `low` finding with no `**Decide:**` line has no block.
- `skipped`: the path and `**Skipped:** <reason>` only.
- `fixed`: no block.

A full block has, in this order:

1. The heading `### <id> - <title>` and the full path with the line.
2. The problem as a concrete case: what someone does, and what goes wrong. One paragraph of at most
   3 short sentences. Leave out side effects that the reader does not need to understand the problem.
3. Optional: one visual, only if it makes the problem or the fix easier to understand. It is a
   simple diff, code snippet (at most 10 lines), or diagram.
4. `**Fix:**` in 1-2 sentences.
5. `**Decide:**` with the question, only if the finding needs a choice of the user.

If a finding comes from a project doc or the spec, or is a copy of an existing symbol, cite that
source with its path. A finding with no block cites it in the title.

## High-impact changes

A numbered list, as in the example. `**Impact:**` tells why the change is hard to undo or how far it
reaches, with the evidence. It cites the id of a related finding and does not describe it.
`**Alternative:**` is optional: the design, the cost that it removes, and its `file:line` evidence.

## Boundary changes

Two blocks. Leave out an empty block.

1. The Mermaid block of the `diagram` skill for the dependencies.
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

## Structure changes

One Mermaid block: the type-level diagram.

## Review guide

A numbered list of the focus files: the path, and the ids of its open findings. No prose. For a
simple change, the guide is one line: `Simple change - no file needs special focus.`

## Existing problems

Problems in code that the change did not touch and did not break. They do not affect the verdict or
the counts.

One list item for each problem, worst first, as in the example: an `E` id, the severity, the path,
and the problem in a paragraph below. A simplicity problem states its count as evidence: callers,
implementations, or forwarding methods. A fixed problem gets its status after the severity:
`- **E1** critical ✅ fixed - ...`.

## Metadata

The lines of the example, in that order. The file name has the author and the date.

- `Scope`: `branch`, `uncommitted`, `staged`, `branch + uncommitted`, `branch + staged`, or
  `commits <log-range>`.
- `Base`: `<parent> (<parent-source>)`.
- `Uncommitted`: `no`, or `yes - <file>, <file>`.
- `Convention docs consulted`: the paths, or `none found`.
- `Spec`: the path, or `none, no drift check`.
- `Stack`: only with stack ranges, after `Spec`: `<branch>, <branch> (bottom first)`.
- `Round <n>`: the reviewed commit and the changes of the round. The first review has the number of
  findings.

## Next round

A round is one audit that updates the review file. A later round changes the previous file in place:

- Keep each finding with its id and severity. A new finding gets the next free ordinal of its
  severity and goes into its severity group. `E` ids follow the same rule.
- A fixed finding: set `✅ fixed` and delete its block.
- A fix that is not complete: set `👀 open`. The block tells what is left.
- A `skipped` finding stays `skipped`.
- Update the verdict, the counts, the guide, and the metadata. Add one `Round` line.
- Keep High-impact changes, Boundary changes, and Structure changes. If the new code changes one of
  them, update it.
- If the previous file has a different format, write the full file in this format, with all its
  findings, ids, and states. Its out-of-scope mentions become existing problems.
