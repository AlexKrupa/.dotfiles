---
name: diagram-c4
description: Use when the user asks for a C4 diagram, a LikeC4 page, or an interactive diagram of a code change with zoom levels. If the `diagram` skill tells you to build this page, also use it.
---

# C4 diagram of a change

Builds one local HTML page with LikeC4. The page has two levels: the build units, then the types
inside each changed unit. The user can switch between before, changes, and after, and can open the
details of each box. The page follows the light or dark mode of the system, with the colors that the
chosen themes of `theme` have when it is built.

The page is only for the user. Do not put it, or its link, in a PR, a ticket, or a repo file.

## Steps

1. Write the model to `~/.ai/<repo>/diagrams/YYYY-MM-DD-<optional-ticket-id>-<topic>.c4`, in the
   structure of `example.c4` in this skill's folder. Read that file first. `<repo>` is the output of
   `~/.config/agents/bin/ai-workspace.sh`.
2. Run `<skill folder>/build.sh <model.c4> <page.html>`, with the page next to the model and the
   same name. It prints the link of the page.
3. If it exits with 1, fix the lines that it prints and run it again. After 3 failures, or after
   exit code 4, stop. Exit code 4 means that `likec4` or the theme file is the problem, not the
   model. Report the last error in the reply and continue with the other work, because the normal
   diagrams do not depend on this page.

If the diagrams of this change are already drawn, use the same units, types, and relationships.
Build one page for each change. If the change has several diagrams, it still gets one page.

## Model

| Part           | Content                                                                                    |
| -------------- | ------------------------------------------------------------------------------------------ |
| `model`        | The code before the change, including everything that the change removes                   |
| `diff change`  | The change. Keep the id `change`, because the page selects it. The title says what changes |
| `extend`       | In `add`: a unit or type that stays but changes inside. It gets the "modified" color       |
| `views`        | `index` for the units, and one view for each added or changed unit                         |
| `-[depends]->` | A dependency between units, with the scope as the title, for example `implementation`      |
| `-[uses]->`    | A relationship between types, for example `calls` or `implements`                          |
| `#start-here`  | The type where the reader starts, the same as the ★ of the normal diagram                  |

- Draw the same scope as the `diagram` skill.
- A removed element also removes its relationships. If both ends of a removed relationship stay,
  list it in `remove`, with the same source, target, kind, and title as in `model`.
- Each unit that has its own view needs `include <unit> with { navigateTo <view> }` in `index`.
  Without it, the user cannot zoom in while the changes are shown.
- Write `autoLayout LeftRight 200 110` in each view. With the default distance, long labels fill the
  space between two boxes.
- Use only the colors `slate` and `muted`, as in the example. `theme.css` sets them for light and
  dark mode.
- `include` in `index` must list the added units, because `*` finds only the units in `model`.

## Details

- `summary`: what the unit or type does, at most 8 words. `technology`: its kind, for example
  `Kotlin library` or `interface`.
- `description`: only for a changed unit or type, 1-2 sentences about the change. Write it in
  `model`, because `extend` cannot replace it.
- `metadata` of a changed or added unit: `files_changed`, `lines` (`+86 -41`), and `tests`. For a
  type: `file` and `lines`. Take the numbers from `git diff --numstat`. Leave out what you do not
  know. In an element or an `extend`, write `metadata` before the nested elements.

## Output

Add this line to the reply:

`📄 C4 page: <link that build.sh printed>`

Keep the `file://` prefix, because without it a click opens the HTML source in an editor.
