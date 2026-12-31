// `$` starts a variable in D2, and the font of D2 has only a tiny ★.
export const quoted = text => JSON.stringify(text).replace(/\$/g, '\\$').replace(/★/g, '⭐')

export const titleLines = title =>
  title ? [`title: ${quoted(title)} { near: top-center; shape: text; style.font-size: 24; style.bold: true }`] : []
