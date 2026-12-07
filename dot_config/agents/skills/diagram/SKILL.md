---
name: diagram
description: Use when the user asks for a diagram of code, a change, a branch, or a flow, or to visualize them. If another skill tells you to draw one, also use it.
---

# Diagram

## Level

- If the dependencies between build units change, draw units.
- If the relationships between types change, draw types.
- If the order of calls matters, draw the interaction.
- A change only inside function bodies gets no diagram.

## Type

| Content | Mermaid type |
| --- | --- |
| Dependencies and calls | `flowchart LR` |
| Order of calls | `sequenceDiagram` |
| States | `stateDiagram-v2` |
| Inheritance | `classDiagram` |
| Stored data | `erDiagram` |

## Edge labels

The label is the relationship kind in the words of the source. Examples: `api`, `implementation`,
`devDependencies`, `calls`, `implements`, `emits`.

## Change marks

Use color and text together. Some renderers ignore styles, and some readers cannot tell red from
green.

| Change | Label | Edge | Border and line |
| --- | --- | --- | --- |
| Added | `+` at the start | solid (`-->`) | green `#2da44e`, `classDef added` |
| Removed | `-` at the start | dotted (`-.->`) | red `#cf222e`, `classDef removed` |
| Unchanged | no mark | solid (`-->`) | default |

`linkStyle` and `-.->` are for `flowchart`. In other types, color the nodes with `classDef` where
the type supports it, and use the `+` and `-` marks on the edges.

A diagram of existing code has no marks and no colors.

## Edge order

Write the added edges first, then the removed edges, then the unchanged edges. `linkStyle` counts
edges from 0 in this order: one `linkStyle` line for the added edges, one for the removed edges.

## Scope

- Draw the changed nodes and edges, and the nodes at the ends of the changed edges.
- Draw unchanged edges only between these nodes.
- If the diagram has more than 15 nodes, draw one diagram for each unit.

## Syntax

- Standard Mermaid.
- Quote every node label and every edge label. In `flowchart`: `id["label"]`, `-->|"label"|`.
  In other types, use the label syntax of the type.
- Short node ids, full names in the labels.
- Color only borders and lines, no fill, so that light and dark themes work.

## Output

One sentence that tells what the diagram shows, then the fenced `mermaid` block.

## Example

A change adds `:core:payments` and removes `:core:legacy`:

```mermaid
flowchart LR
  checkout[":feature:checkout"] -->|"+ api"| payments["+ :core:payments"]:::added
  payments -->|"+ implementation"| network[":core:network"]
  checkout -.->|"- implementation"| legacy["- :core:legacy"]:::removed
  checkout -->|"implementation"| network
  classDef added stroke:#2da44e,stroke-width:2px
  classDef removed stroke:#cf222e,stroke-width:2px
  linkStyle 0,1 stroke:#2da44e,stroke-width:2px
  linkStyle 2 stroke:#cf222e,stroke-width:2px
```
