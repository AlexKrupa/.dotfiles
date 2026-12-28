# Review guide rules

Shared by `review-diff` (for review files) and `draft-pr` (for PR descriptions). Each skill adds its
own parts: `review-diff` adds findings, `draft-pr` adds commit-by-commit review.

## High-impact changes

A high-impact change is a correct, intended change that readers must know about before the merge,
because it is hard to undo or affects many places. Use the commit messages and the diff to tell
whether a change is intended.

Only these count as high-impact changes, and each needs evidence:

- **Stored data change** - the change alters or removes data that persists across deploys, and
  undoing it needs a migration or loses data: DB schema and migrations, serialized or stored fields,
  storage keys, cache keys or cached formats, file formats, analytics event names, deep links, flag
  names, data deletion. Evidence: what is stored, and the line that writes it.
- **Wide reach** - the change alters the behavior of an existing shared utility, base class, shared
  DI module, or build logic that many places use. Evidence: the call-site or module count from a
  search. Use your judgment for "many". A new shared symbol with few callers does not count.
- **Contract break** - a network or schema contract (GraphQL, REST, protobuf) changes so that older
  or newer clients cannot read it. Evidence: the contract and its consumer. A compatible change,
  such as a new optional field, does not count. A slow mobile release is not a reason on its own.
- **Architecture** - the change adds a layer that other build units use, moves a boundary between
  build units, or adds an external library that many build units will use, for example an HTTP, DI,
  or persistence library. A build unit is a module, package, crate, or workspace member, depending
  on the build tool. Evidence: the build units that use the layer or library, from the manifests or
  a search.

These do not count: new tables, fields, or keys without existing data, internal refactors, test
code, changes behind a disabled flag, a DI module that provides only local dependencies, and a layer
or external library that only one build unit uses.

Be conservative. Most diffs have none, and 0-3 is typical. This is a soft limit: list more if the
diff has more independent stored data changes. Group related changes: three cache keys that move to
one new format are one item.

## Focus files

Focus files are the files a reviewer should read first. A focus file contains one of these:

- the core behavior change of the branch
- a new or changed public API, schema, or contract
- invasive or high-risk code: concurrency, security, data migration, a moved module boundary
- a high-impact change

Pick at most 5 focus files, in this order:

1. Files with invasive or high-risk code.
2. The other focus files in dependency order: types and contracts, then the logic that uses them,
   then callers and wiring, then tests.

If there are no focus files (for example in a rename, a version bump, or a one-function fix), the
diff is a simple change.
