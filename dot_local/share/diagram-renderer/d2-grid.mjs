// A diagram whose elements have fixed places in a grid, and its D2 source.

import { UnsupportedSyntax, labelText, markColor, singleLineText } from './mermaid-source.mjs'
import { attributeLines, edgeLine, frameStyle, styleLines } from './d2-graph.mjs'
import { quoted, titleLines } from './d2-source.mjs'
import { restoreEntities } from './mermaid-parser.mjs'
import { colors } from './theme.mjs'

// The color of normal lines is not the first one, so that a lane does not look like a box without a lane.
const LANE_ROLES = ['series2', 'series3', 'series5', 'series1', 'series6']
export const laneColor = index => colors()[LANE_ROLES[index % LANE_ROLES.length]]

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

/** A code block of D2 has fixed colors. Here, lines of the same length keep their spaces and start at the left. */
const codeCell = text => {
  const lines = text.split('\n')
  const columnCount = Math.max(...lines.map(line => line.length))
  return {
    label: lines.map(line => line.padEnd(columnCount).replaceAll(' ', '\u00a0')).join('\n'),
    style: { font: 'mono', 'font-size': 14, bold: false, fill: colors().background, stroke: colors().mutedLine },
  }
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
      const { label = '', attributes = {}, style = {}, grid } = cell.code === undefined ? cell : codeCell(cell.code)
      paths.set(cell, prefix + key)
      lines.push(`${key}: ${quoted(label)} {`, ...attributeLines(attributes), ...styleLines(grid ? { ...frameStyle(), bold: true, ...style } : style))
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
