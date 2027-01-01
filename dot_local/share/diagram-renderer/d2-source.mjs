import { colors } from './theme.mjs'

/** D2 derives all its other colors from these. */
export const themeLine = () => {
  const { background, box, strongBox, text, mutedText, line, series5 } = colors()
  const overrides = {
    N1: text, N2: mutedText, N3: mutedText, N4: strongBox, N5: strongBox, N6: box, N7: background,
    B1: line, B2: line, B3: strongBox, B4: strongBox, B5: strongBox, B6: box,
    AA2: series5, AA4: strongBox, AA5: box, AB4: strongBox, AB5: box,
  }
  return `vars: { d2-config: { theme-overrides: { ${Object.entries(overrides).map(([name, color]) => `${name}: "${color}"`).join('; ')} } } }`
}

// `$` starts a variable in D2, and the font of D2 has only a tiny ★.
export const quoted = text => JSON.stringify(text).replace(/\$/g, '\\$').replace(/★/g, '⭐')

export const titleLines = title =>
  title ? [`title: ${quoted(title)} { near: top-center; shape: text; style.font-size: 24; style.bold: true }`] : []
