# Review file format

The format of the review files written by `review-diff`, `review-me`, `review-pr`, and the review
watch.

## Example

````markdown
# Review: feat/watch (vs origin/main)

**Verdict:** Fix - `H1`

**Open:** 1 high, 1 medium, 1 low. **Resolved:** 2.

## Findings

| Id  | Status     | Finding                                 | Where                      |
| --- | ---------- | --------------------------------------- | -------------------------- |
| H1  | 👀 open    | "Stop watch" leaves the review watch on | `kamaji/src/server.rs:135` |
| M1  | ✅ fixed   | No test for the takeover rule           | `kamaji/src/start.rs:29`   |
| M2  | 👀 open    | Key rule exists in two places           | `kamaji/src/key.rs:64`     |
| L1  | 💤 skipped | Unreachable `Role::Hub` arm             | `kamaji/src/start.rs:55`   |
| L2  | 👀 open    | Vague name `flags`                      | `kamaji/src/work.rs:12`    |

## Details

### H1 - "Stop watch" leaves the review watch on

`kamaji/src/server.rs:135`

You say "stop watch" in a review worktree. The command reports success, but the review watch keeps
running. `unwatch` looks only for an author watch.

```diff
- store.unwatch(author_key)
+ for key in session.watches_in(worktree) { store.unwatch(key) }
```

**Fix:** `unwatch` ends all watches of the session in this worktree.

**Decide:** end them all, or exit 1 when no watch matched?

### M2 - Key rule exists in two places

`kamaji/src/key.rs:64`

`key.rs` and `store.rs:18` both build the review key. A change to one of them gives a watch that
`unwatch` cannot find.

**Fix:** `store.rs` calls `review_key()`.

### L1 - Unreachable `Role::Hub` arm

`kamaji/src/start.rs:55`

**Skipped:** the match needs the arm to be exhaustive.

## High-impact changes

1. `kamaji/src/store.rs:40` - The watch key gets the PR number.

   **Impact:** the daemon cannot read the keys that are on disk (`store.rs:52`). See `H1`.

   **Alternative:** a version field, as in `kamaji/src/events.rs:12`. It keeps the old keys.

## Review guide

1. `kamaji/src/server.rs` - `H1`
2. `kamaji/src/worktrees.rs`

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
  problems, Metadata. Leave out empty sections, except Findings.
- State each fact in one section only. Other sections refer to it by id.
- A blank line separates headings, paragraphs, visuals, and list items longer than one line. A
  paragraph has at most 2 sentences. The problem description of a finding can have 3.
- Leave out notes such as "checked, is correct" and small differences from the plan.

## Verdict and counts

The first match applies:

- `Rework`: the approach is wrong, so single fixes do not help.
- `Fix`: a `critical` or `high` finding is open.
- `Merge`: all other cases, even with open `medium` or `low` findings.

After `Rework` and `Fix`, list only the ids of the findings that caused the verdict. `Merge` has no
ids: `**Verdict:** Merge`.

The counts line shows the number of open findings per severity, worst first, without the zeros.
`Resolved` is the number of `fixed` and `skipped` findings. If nothing is open, the line is
`**Open:** none. **Resolved:** 2.`

## Findings

One table, sorted by severity, then by number. If there are no findings, write `No findings.`
instead of the table.

- **Id**: `C` critical, `H` high, `M` medium, or `L` low, followed by a number. Each severity has
  its own numbering, starting at 1. An id and its severity never change.
- **Status**: `👀 open`, `✅ fixed`, or `💤 skipped` (the user or the review declined it).
- **Finding**: a title of at most 10 words.
- **Where**: the full path and the line.

In the stack scope, add a `Branch` column before `Where`. A finding belongs to the branch whose range
contains the commit that `git blame` shows for its lines. A finding about missing code belongs to
the branch of its plan task, or to the top branch if there is none.

## Details

The block of each finding depends on its status. Keep the order of the table:

- `open`: a full block. An open `low` finding without a `**Decide:**` line gets no block.
- `skipped`: the path and `**Skipped:** <reason>` only.
- `fixed`: no block.

A full block has, in this order:

1. The heading `### <id> - <title>` and the full path with the line.
2. The problem as a concrete case: what someone does, and what goes wrong. One paragraph of at most
   3 short sentences. Leave out side effects that are not needed to understand the problem.
3. Optional: one visual, only if it makes the problem or the fix easier to understand. It is a
   simple diff, code snippet (at most 10 lines), or diagram.
4. `**Fix:**` in 1-2 sentences.
5. `**Decide:**` with the question, only if the user has to make a choice.

If a finding comes from a project doc or the spec, or is a copy of an existing symbol, cite that
source with its path. If the finding has no block, cite the source in the title.

## High-impact changes

A numbered list, as in the example. `**Impact:**` explains why the change is hard to undo or how
much it affects, with the evidence. Refer to related findings by id, without describing them.
`**Alternative:**` is optional: the other design, the cost it avoids, and its `file:line` evidence.

## Boundary changes

Two blocks. Leave out an empty block.

1. The dependency diagram of the `diagram` skill: one Mermaid block, or one for each unit if the
   change is large.
2. One text code block for "Visibility" and "Moves". In each group, added lines go first, then
   removed lines.

```mermaid
flowchart LR
  checkout["★ :feature:checkout"]:::changed -->|"+ api"| payments["+ :core:payments"]:::added
  payments -->|"+ implementation"| network[":core:network"]
  checkout -.->|"- implementation"| legacy["- :core:legacy"]:::removed
  subgraph legend["Legend"]
    direction LR
    l1["+ added"]:::added
    l2["- removed"]:::removed
    l3["changed inside"]:::changed
    l4["not changed"]
    l1 ~~~ l2 ~~~ l3 ~~~ l4
  end
  classDef added stroke:#2da44e,stroke-width:2px
  classDef removed stroke:#cf222e,stroke-width:2px
  classDef changed stroke:#d4a72c,stroke-width:2px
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

Write names and scopes only, without versions, signatures, or finding ids.

## Structure changes

The type-level diagram of the `diagram` skill: one Mermaid block, or one for each unit if the change is
large.

## Review guide

A numbered list of the focus files, each with its path and the ids of its open findings. No prose.
For a simple change, write one line instead: `Simple change - no file needs special focus.`

## Existing problems

Problems in code that the change did not touch and did not break. They do not affect the verdict or
the counts.

One list item for each problem, worst first, as in the example: an `E` id, the severity, the path,
and the problem in a paragraph below. For a simplicity problem, give a count as evidence: callers,
implementations, or forwarding methods. For a fixed problem, add the status after the severity:
`- **E1** critical ✅ fixed - ...`.

## Metadata

The same lines as in the example, in that order. The author and the date are in the file name.

- `Scope`: `branch`, `uncommitted`, `staged`, `branch + uncommitted`, `branch + staged`, or
  `commits <log-range>`.
- `Base`: `<parent> (<parent-source>)`.
- `Uncommitted`: `no`, or `yes - <file>, <file>`.
- `Convention docs consulted`: the paths, or `none found`.
- `Spec`: the path, or `none, no drift check`.
- `Stack`: only in the stack scope, after `Spec`: `<branch>, <branch> (bottom first)`.
- `Round <n>`: the reviewed commit and what changed in that round. For the first review, write the
  number of findings.

## Next round

A round is one audit that updates the review file. Later rounds edit the existing file in place:

- Keep each finding with its id and severity. A new finding gets the next free number for its
  severity and goes with the others of that severity. The same applies to `E` ids.
- A fixed finding: set `✅ fixed` and delete its block.
- An incomplete fix: set `👀 open`, and say in the block what is left to do.
- A `skipped` finding stays `skipped`.
- Update the verdict, the counts, the guide, and the metadata. Add one `Round` line.
- Keep High-impact changes, Boundary changes, and Structure changes. If the new code changes one of
  them, update it.
- If the previous file uses a different format, rewrite the whole file in this format. Keep all
  findings, ids, and statuses. Out-of-scope notes become existing problems.
