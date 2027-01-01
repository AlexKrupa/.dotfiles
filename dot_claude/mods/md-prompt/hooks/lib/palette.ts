// Shared vocabulary of the painter: the `Decoration` shape the engine takes and the colours we use.
// Pure data, no logic. `mdprompt.ts` re-exports everything here, so callers keep importing from there.

import { COLORS } from "./colors"
import type { TokenKind } from "./highlight"

export type Decoration = {
  start: number
  end: number
  color?: string
  backgroundColor?: string
  dimColor?: boolean
  bold?: boolean
  italic?: boolean
  underline?: boolean
  strikethrough?: boolean
}

/** What a run says about its characters; `start`/`end` are added when it is emitted. */
export type Style = Omit<Decoration, "start" | "end">

// Colour roles as Neovim paints Markdown with `Mofiqul/dracula.nvim` and `render-markdown.nvim`.
// Everything that is only a marker (`#`, `|`, `**`, `---`) is `dimColor` instead.
export const PALETTE = {
  codeBg: COLORS.surface,
  codeFg: COLORS.foreground,
  fence: COLORS.comment,
  lang: COLORS.cyan,
  inlineBg: COLORS.surface,
  inlineFg: COLORS.yellow,
  /** h1 to h6 */
  heading: [COLORS.foreground, COLORS.pink, COLORS.cyan, COLORS.green, COLORS.purple, COLORS.orange],
  link: COLORS.orange,
  /** list bullets and ordered-list numbers */
  bullet: COLORS.cyan,
  /** `[ ]`: still to do */
  taskTodo: COLORS.cyan,
  /** `[x]`: done */
  taskDone: COLORS.cyan,
  /** inline HTML / XML tags, `<thinking>` and friends */
  tag: COLORS.cyan,
  /** `&amp;` `&#39;` */
  entity: COLORS.orange,
  token: {
    keyword: COLORS.pink,
    string: COLORS.yellow,
    comment: COLORS.comment,
    number: COLORS.purple,
    type: COLORS.cyan,
    literal: COLORS.purple,
    add: COLORS.green,
    del: COLORS.red,
    meta: COLORS.cyan,
  } satisfies Record<TokenKind, string>,
} as const

/** A draft this long is left unpainted: the box stays responsive and nobody writes this in a prompt box. */
export const MAX_CHARS = 60_000
