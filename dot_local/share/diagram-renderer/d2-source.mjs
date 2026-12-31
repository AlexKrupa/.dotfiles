// What the D2 writers share.

export const MARK_WIDTH = 3

/** A D2 string. `$` starts a variable in D2. */
export const quoted = text => JSON.stringify(text).replace(/\$/g, '\\$')

export const titleLines = title =>
  title ? [`title: ${quoted(title)} { near: top-center; shape: text; style.font-size: 24; style.bold: true }`] : []
