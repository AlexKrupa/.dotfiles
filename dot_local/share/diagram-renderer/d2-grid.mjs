// A diagram whose elements have fixed places in a grid, and its D2 source.

import { UnsupportedSyntax, labelText, markColor, singleLineText } from './mermaid-source.mjs'
import { FRAME, attributeLines, edgeLine, styleLines } from './d2-graph.mjs'
import { quoted, titleLines } from './d2-source.mjs'
import { restoreEntities } from './mermaid-parser.mjs'

export const LANE_COLORS = ['#8be9fd', '#ffb86c', '#ff79c6', '#bd93f9', '#f1fa8c']
export const laneColor = index => LANE_COLORS[index % LANE_COLORS.length]

/** Text without a box, which fills a cell and has its middle there. */
export const PLAIN_TEXT = { fill: 'transparent', stroke: 'transparent', bold: false }

/** Keeps a small cell small in a large row or column. Lines must go to `cell`, not to this frame. */
export const keepSize = cell => ({
  attributes: { width: 'fit', height: 'fit' },
  style: PLAIN_TEXT,
  grid: { options: { padding: 0 }, rows: [[cell]] },
})

export const textOf = raw => labelText(restoreEntities(`${raw ?? ''}`))

export const titleOf = ({ title, db }) =>
  singleLineText(restoreEntities((db.getCommonDb?.() ?? db).getDiagramTitle?.() || title || ''))

export const transpose = rows => {
  const columnCount = Math.max(0, ...rows.map(row => row.length))
  return Array.from({ length: columnCount }, (_, column) => rows.map(row => row[column] ?? null))
}

const codeLines = text => {
  // D2 ends a block at the same number of bars.
  const bars = '|'.repeat(Math.max(0, ...(text.match(/\|+/g) ?? []).map(run => run.length)) + 1)
  // `${` starts a variable. A block has no escape for it, so an invisible character separates the two.
  return [`${bars}txt`, text.replace(/\$\{/g, '$\u200b{'), bars]
}

/**
 * `rows` has a cell or null for each place. A cell in several places is one large cell.
 *
 * A cell is `{ label, attributes, style, grid }`. With `grid`, it is a frame around other cells. With
 * `code` in place of `label`, it is text that keeps its spaces. `options` are D2 options of the grid.
 */
export const gridToD2 = ({ title, options, rows, edges = [] }) => {
  const paths = new Map()
  let cellCount = 0
  const gridLines = ({ options, rows }, prefix) => {
    const columnCount = Math.max(0, ...rows.map(row => row.length))
    const cells = new Set(rows.flat().filter(Boolean))
    if (!cells.size) return []
    const keys = new Map([...cells].map(cell => [cell, `c${cellCount++}`]))
    const names = rows.map(row => Array.from({ length: columnCount }, (_, column) => keys.get(row[column]) ?? '_').join(' '))
    const lines = ['layout: grid {', ...attributeLines(options), 'map: |', ...names, '|', '}']
    for (const [cell, key] of keys) {
      const { label = '', code, attributes = {}, style = {}, grid } = cell
      paths.set(cell, prefix + key)
      lines.push(...(code === undefined ? [`${key}: ${quoted(label)}`] : [`${key}: ${codeLines(code).join('\n')}`]))
      lines.push(`${key}: {`, ...attributeLines(attributes), ...styleLines(grid ? { ...FRAME, bold: true, ...style } : style))
      if (grid) {
        const content = gridLines(grid, `${prefix}${key}.`)
        lines.push(...(content.length ? content : ['label.near: top-center']))
      }
      lines.push('}')
    }
    return lines
  }
  const cellLines = gridLines({ options, rows }, '')
  const lineOf = edge => {
    if (!paths.has(edge.source) || !paths.has(edge.target)) throw new UnsupportedSyntax('a line to an element that does not exist')
    const color = markColor(edge.label ?? '')
    return edgeLine({}, color ? { ...edge, style: { stroke: color, ...edge.style } } : edge, paths)
  }
  return [...titleLines(title), ...cellLines, ...edges.map(lineOf)].join('\n')
}
