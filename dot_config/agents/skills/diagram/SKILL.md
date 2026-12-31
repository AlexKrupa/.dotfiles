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
- If only function bodies change, do not draw a diagram, unless the user asks for one.

## Type

| Content                         | Mermaid type      |
| ------------------------------- | ----------------- |
| Dependencies between units      | `flowchart LR`    |
| Relationships between types     | `flowchart LR`    |
| Order of calls                  | `sequenceDiagram` |
| States                          | `stateDiagram-v2` |
| Inheritance, or class members   | `classDiagram`    |
| Stored data                     | `erDiagram`       |

Use the same type in a terminal reply and in a Markdown file.

In a diagram of types, draw one frame (`subgraph`) for each unit and put its types inside. The edges
go from type to type, across the frames.

## Edge labels

The label is the kind of relationship, using the terms from the source. Examples: `api`,
`implementation`, `devDependencies`, `calls`, `implements`, `emits`.

## Change marks

| Change         | Label            | Edge            | Border and line                                      |
| -------------- | ---------------- | --------------- | ---------------------------------------------------- |
| Added          | `+` at the start | solid (`-->`)   | green `#2da44e`, `classDef added`                    |
| Removed        | `-` at the start | dotted (`-.->`) | red `#cf222e`, `classDef removed`                    |
| Changed inside | no mark          | none            | yellow `#d4a72c`, `classDef changed`                 |
| Affected       | no mark          | solid (`-->`)   | orange `#e16f24` with dashes, `classDef affected`    |
| Not changed    | no mark          | solid (`-->`)   | default                                              |

- Use exactly these colors. The local renderer replaces them with the colors of its dark theme.
- Added and removed always have the text mark and the color, because some readers cannot tell red
  from green. A frame gets only the text mark.
- Start: put one `★` on the box where the reader should start, after the mark: `"★ PayUseCase"`,
  `"+ ★ PaymentGateway"`. In a review, it is the box of the first focus file.
- `linkStyle` and `-.->` are for `flowchart`. In other types, color the boxes with `classDef` where
  the type supports it, and use the `+` and `-` marks on the edges.

A diagram of existing code has no marks, no colors, no `★`, and no legend.

## Legend

Each `flowchart` with change marks ends with a legend: a `subgraph` with the id `legend`, as in the
examples. List only the marks that the diagram uses, and connect its boxes with `~~~`. Put it after
all other edges, because `linkStyle` also counts the `~~~` links. Other types have no legend.

## Edge order

Write the added edges first, then the removed edges, then the other edges. `linkStyle` counts edges
from 0 in this order: one `linkStyle` line for the added edges, one for the removed edges.

## Scope

- Units: draw the changed units, and the units at the ends of the changed edges.
- Types: draw the changed types and their direct neighbors. Leave out everything else in a unit.
- Draw unchanged edges only between these boxes.
- Dependents: draw the code that uses a changed box as "affected" only in these cases:
  - A public signature or public behavior changes.
  - A unit is removed.
  - An `api` dependency, or another dependency that dependents can see, is removed.
- Draw each direct dependent as one box. Draw all indirect dependents together as one box with their
  number, for example `2 indirect`.
- If the diagram has more than 15 boxes without the legend, draw one diagram for each unit.

## Syntax

- Standard Mermaid.
- Quote every box label and every edge label. In `flowchart`: `id["label"]`, `-->|"label"|`. In
  other types, use the label syntax of the type.
- Short ids, full names in the labels.
- Color only borders and lines, no fill, so that light and dark themes work.

## Output

One sentence that says what the diagram shows, then the fenced `mermaid` block.

For a change diagram of units or types in a reply or a review file, also use the `diagram-c4` skill.

## Examples

Units. `:feature:checkout` replaces `:core:legacy`, which it exposed to `:app`, with `:core:payments`:

```mermaid
flowchart LR
  checkout["★ :feature:checkout"]:::changed -->|"+ api"| payments["+ :core:payments"]:::added
  payments -->|"+ implementation"| network[":core:network"]
  checkout -.->|"- api"| legacy["- :core:legacy"]:::removed
  app[":app"]:::affected -->|"implementation"| checkout
  indirect["2 indirect"]:::affected -->|"implementation"| app
  subgraph legend["Legend"]
    direction LR
    l1["+ added"]:::added
    l2["- removed"]:::removed
    l3["changed inside"]:::changed
    l4["affected"]:::affected
    l5["not changed"]
    l1 ~~~ l2 ~~~ l3 ~~~ l4 ~~~ l5
  end
  classDef added stroke:#2da44e,stroke-width:2px
  classDef removed stroke:#cf222e,stroke-width:2px
  classDef changed stroke:#d4a72c,stroke-width:2px
  classDef affected stroke:#e16f24,stroke-width:2px,stroke-dasharray:6 4
  linkStyle 0,1 stroke:#2da44e,stroke-width:2px
  linkStyle 2 stroke:#cf222e,stroke-width:2px
```

Types. The payment call moves from `LegacyBiller` to an interface in a new unit:

```mermaid
flowchart LR
  subgraph checkout[":feature:checkout"]
    vm["CheckoutViewModel"]
    pay["★ PayUseCase"]:::changed
  end
  subgraph payments["+ :core:payments"]
    gateway["+ PaymentGateway"]:::added
    http["+ HttpPaymentGateway"]:::added
  end
  subgraph legacy["- :core:legacy"]
    biller["- LegacyBiller"]:::removed
  end
  pay -->|"+ calls"| gateway
  http -->|"+ implements"| gateway
  pay -.->|"- calls"| biller
  vm -->|"calls"| pay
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
