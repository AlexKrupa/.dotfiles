# Boundary changes and structure changes

The rules of `review-diff` for these two sections of the review file.
`~/.config/agents/references/review-file.md` has their format.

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
`git diff -M --name-status <parent>...<tip>`. A move inside one unit is not in the
list. Test code is not in the list.

If more units depend on the new unit than on the old unit, add `(wider)`. If fewer units depend on
it, add `(narrower)`. If the direction is not clear, add no tag.

In re-review mode, keep the section. If a modified file is a manifest, shared build logic, or a file
with a line in the section, draw the diagram and write the text block again.

## Structure changes

If the diff adds, removes, or changes relationships between types, draw one type-level diagram with
the `diagram` skill. A change only inside function bodies gets no section.

In re-review mode, if a modified file has a type in the diagram, draw the diagram again. Else, keep
it.
