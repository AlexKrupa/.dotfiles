---
name: diagram
description: Use when the user asks for a diagram of code, a change, a branch, or a flow, or to visualize them. Also use before you draw a chart of numbers in Mermaid (`xychart-beta`, `pie`). If another skill tells you to draw one, also use it.
---

# Diagram

For charts of numbers, only the "Data charts" section applies.

## Level

- If the dependencies between build units change, draw units.
- If the relationships between types change, draw types.
- If the order of calls matters, draw the interaction.
- If only function bodies change, do not draw a diagram.

## Type

| Content                                           | Mermaid type      |
| ------------------------------------------------- | ----------------- |
| Dependencies and calls                            | `flowchart LR`    |
| Order of calls                                    | `sequenceDiagram` |
| States                                            | `stateDiagram-v2` |
| References between types                          | `flowchart TD`    |
| Inheritance, or class members, in a Markdown file | `classDiagram`    |
| Stored data                                       | `erDiagram`       |

Use `classDiagram` only in Markdown files. In a terminal reply, draw all relationships between types
as `flowchart TD`, with the relation kind as the edge label (`"extends"`, `"implements"`). The
terminal renderer puts 3 rows between ranks of a `flowchart TD` with edge labels, but only 1 row in
a `classDiagram`, where the labels overlap.

## Edge labels

The label is the kind of relationship, using the terms from the source. Examples: `api`,
`implementation`, `devDependencies`, `calls`, `implements`, `emits`.

## Change marks

Use color and text together. Some renderers ignore styles, and some readers cannot tell red from
green.

| Change    | Label            | Edge            | Border and line                   |
| --------- | ---------------- | --------------- | --------------------------------- |
| Added     | `+` at the start | solid (`-->`)   | green `#2da44e`, `classDef added` |
| Removed   | `-` at the start | dotted (`-.->`) | red `#cf222e`, `classDef removed` |
| Unchanged | no mark          | solid (`-->`)   | default                           |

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
- Quote every node label and every edge label. In `flowchart`: `id["label"]`, `-->|"label"|`. In
  other types, use the label syntax of the type.
- Short node ids, full names in the labels.
- Color only borders and lines, no fill, so that light and dark themes work.

## Output

One sentence that says what the diagram shows, then the fenced `mermaid` block.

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

## Data charts

| Content                                           | Form                                                           |
| ------------------------------------------------- | -------------------------------------------------------------- |
| 4 or fewer values that are not parts of one whole | a sentence or a table                                          |
| Values by name, for example modules               | `xychart-beta` with one `bar`, largest value first             |
| Values over time, versions, or sizes              | `xychart-beta` with `line`, in natural order, at most 4 series |
| 2 to 5 parts of one whole                         | `pie showData`                                                 |
| Before and after                                  | a table, or one `bar` of the difference                        |

- Always set the y range. For bars, include 0: `y-axis "Build time (s)" 0 --> 70`. The automatic
  range cuts off the bars and exaggerates the differences.
- Never use two `bar` series in one chart, because Mermaid draws them on top of each other and some
  values are hidden.
- If a chart has two or more lines, name each one: `line "p95" [150, 160]`.
- Calculate each number in the title and the text from the data.
- Do not add config frontmatter (`---`) in a terminal reply or a local note, because the terminal
  cannot draw charts that have it.

|                                           | Terminal reply                                                                          | Markdown file      |
| ----------------------------------------- | --------------------------------------------------------------------------------------- | ------------------ |
| Finding, for example "p95 doubled in 2.3" | in the sentence above the chart                                                         | in the chart title |
| Chart title                               | short, with the unit, because long titles are cut off and the y-axis title is not shown | the finding        |

If an `xychart-beta` goes in a repo file or a PR description, start the block with these colors. The
default first color is almost invisible on white:

```yaml
---
config:
  themeVariables:
    xyChart:
      plotColorPalette: "#2C88D9, #D55E00, #009E73, #CC79A7"
---
```
