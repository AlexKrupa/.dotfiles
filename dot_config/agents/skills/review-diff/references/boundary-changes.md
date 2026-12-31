# Boundary changes and structure changes

How `review-diff` writes these two sections of the review file. Their format is in
`~/.config/agents/references/review-file.md`.

## Boundary changes

List the changes to the boundaries between build units. A build unit is a module, package, crate, or
workspace member, depending on the build tool. Source directories are not build units. The section
has three groups: dependencies, visibility, and moves. Omit an empty group.

### Dependencies

1. Find the build units and their manifests, for example `settings.gradle.kts` and
   `build.gradle.kts`, `package.json` workspaces, `Cargo.toml`, `go.mod`, `pyproject.toml`, or
   `pom.xml`.
2. Compare the manifests at the parent and at the tip (`git show <parent>:<path>`). Also compare
   shared build logic that adds a dependency to many units, for example a convention plugin or a
   shared build script. Every unit that uses that logic gets the dependency.
3. Draw one edge for each added or removed dependency, and one node for each added or removed unit.
   The edge label is the dependency scope from the manifest, for example `api` or `devDependencies`.
   If the diff adds an external library to a unit or removes it from a unit, draw an edge for it. A
   version change is not a dependency change.

Dependencies come from the manifests, not from imports. If the imports do not match a manifest (an
unused or missing dependency), list the dependency from the manifest and write a finding.

- An edge from A to B means that A depends on B.
- The `diagram` skill has the rules for the affected dependents. Find them in the manifests at the
  parent.
- Put the `★` on the unit of the first file in the review guide.
- Use the unit names from the manifests.
- When shared build logic gives the same dependency to many units, draw one edge for each unit.
  Mention the logic in the label: `+ implementation (shop.feature plugin)`.

### Visibility

Write one line for each declaration that exists both at the parent and at the tip and has a
different visibility. This includes changes made only for tests, for example `private` to
`internal`. Use the terms of the language: a modifier (`internal`, `pub(crate)`), a Go name that
changes case, or an entry in the npm `exports` field. A new declaration is not a visibility change.
Leave out test code.

If more code can use the declaration, add `(wider)`. If less code can use it, add `(narrower)`.

### Moves

Find the files that move to a different build unit with
`git diff -M --name-status <parent>...<tip>`. Leave out moves within one unit, and test code.

If more units depend on the new unit than on the old unit, add `(wider)`. If fewer units depend on
it, add `(narrower)`. If the direction is not clear, add no tag.

In re-review mode, keep the section. If a modified file is a manifest, shared build logic, or a file
with a line in the section, redo the diagram and the text block.

## Structure changes

If the diff adds, removes, or changes relationships between types, draw a type-level diagram with
the `diagram` skill. Leave the section out if only function bodies changed.

Put the `★` on the type in the first file of the review guide. If the diagram needs the affected
dependents, search for the references to the changed type at the tip, and to a removed type at the
parent. If there are more than 15 boxes, the section has one diagram for each unit.

In re-review mode, redraw the diagram if a modified file contains a type shown in it. Otherwise,
keep it.
