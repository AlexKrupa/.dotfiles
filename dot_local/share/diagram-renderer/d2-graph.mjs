// A diagram with boxes, tables, frames, and lines, and its D2 source.

import { BACKGROUND, UnsupportedSyntax, labelText, markColor } from './mermaid-source.mjs'
import { quoted, titleLines } from './d2-source.mjs'

const LEGEND_ID = 'legend'
const TURNED = { right: 'down', left: 'down', down: 'right', up: 'right' }
export const DIRECTIONS = { LR: 'right', RL: 'left', BT: 'up', TB: 'down', TD: 'down' }
export const FRAME = { 'font-size': 18, fill: '#21222c', stroke: '#6272a4' }
const MARK_WIDTH = 3
const HEADER = '#6272a4'
const FOREGROUND = '#f8f8f2'
const INVISIBLE = '\u200b'

export class Graph {
  direction = 'down'
  // D2 settings of the whole picture, for example a grid.
  attributes = {}
  nodes = new Map()
  edges = []
  groups = new Map()
  openGroups = []
  classes = new Map()
  classNames = new Map()
  styles = new Map()
  // Mermaid moves a state to the last group that mentions it, and a node to the first one.
  hasExclusiveGroups = false

  mention(id) {
    this.openGroups.at(-1)?.mentioned.push(id)
    if (!this.nodes.has(id)) this.nodes.set(id, { label: labelText(id), attributes: {} })
    return this.nodes.get(id)
  }

  define(id, label, attributes = {}) {
    Object.assign(this.mention(id), { label, attributes })
  }

  open(id, label) {
    if (this.groups.has(id)) throw new UnsupportedSyntax(`second group with the id ${id}`)
    this.openGroups.at(-1)?.mentioned.push(id)
    const group = { id, label, mentioned: [] }
    this.groups.set(id, group)
    this.openGroups.push(group)
  }

  close() {
    if (!this.openGroups.length) throw new UnsupportedSyntax('no open group')
    const group = this.openGroups.pop()
    for (const id of group.mentioned) {
      const member = this.groups.get(id) ?? this.nodes.get(id)
      if (member !== group) this.setParent(id, member, group.id)
    }
  }

  /** Adds a group of a parsed diagram. Its parent must be there already. */
  addGroup(id, label, parent, attributes = {}) {
    this.checkNew(id, parent)
    this.groups.set(id, { id, label, parent, attributes, mentioned: [] })
  }

  /** Adds a node of a parsed diagram. With `rows`, it is a table: [name, type, marker] for each row. */
  addNode(id, { label, attributes = {}, rows, parent }) {
    this.checkNew(id, parent)
    this.nodes.set(id, { label, attributes, rows, parent })
  }

  /** Adds a line of a parsed diagram. A label with a mark gives it a color. */
  addEdge(edge) {
    for (const id of [edge.source, edge.target]) {
      if (!this.nodes.has(id) && !this.groups.has(id)) throw new UnsupportedSyntax(`a line to ${id}, which does not exist`)
    }
    const color = markColor(edge.label)
    this.edges.push(color ? { ...edge, style: { stroke: color, ...edge.style } } : edge)
  }

  checkNew(id, parent) {
    if (this.nodes.has(id) || this.groups.has(id)) throw new UnsupportedSyntax(`second element with the id ${id}`)
    if (parent !== undefined && !this.groups.has(parent)) throw new UnsupportedSyntax(`${id} is in ${parent}, which does not exist`)
  }

  setParent(id, member, parentId) {
    if (this.hasExclusiveGroups && member.parent && member.parent !== parentId) {
      throw new UnsupportedSyntax(`${id} is in ${member.parent} and in ${parentId}`)
    }
    // Two groups can mention each other.
    for (let outer = parentId; outer; outer = this.groups.get(outer)?.parent) if (outer === id) return
    member.parent ??= parentId
  }

  addClass(ids, name) {
    for (const id of ids) this.classNames.set(id, [...(this.classNames.get(id) ?? []), name])
  }

  defineClass(names, properties) {
    for (const name of names) this.classes.set(name, { ...this.classes.get(name), ...properties })
  }

  addStyle(ids, properties) {
    for (const id of ids) this.styles.set(id, { ...this.styles.get(id), ...properties })
  }

  styleOf(id) {
    const classes = ['default', ...(this.classNames.get(id) ?? [])]
    return Object.assign({}, ...classes.map(name => this.classes.get(name)), this.styles.get(id))
  }
}

const luminance = color => {
  const hex = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(color)?.[1]
  if (!hex) return null
  const channels = hex.length === 3 ? [...hex].map(digit => digit + digit) : hex.match(/../g)
  const [red, green, blue] = channels.map(channel => parseInt(channel, 16) / 255)
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue
}

/** Styles that Mermaid sources set for light pages must stay readable on the dark background. */
export const shapeStyle = ({ 'stroke-width': width, 'stroke-dasharray': dash, ...colors }) => {
  const [fill, stroke, color] = [colors.fill, colors.stroke, colors.color].map(toHex)
  const style = {}
  if (fill) {
    style.fill = fill
    const isLight = luminance(fill) > 0.5
    const isReadable = color && Math.abs((luminance(color) ?? 0.5) - (luminance(fill) ?? 0.5)) > 0.35
    if (isReadable) style['font-color'] = color
    else if (isLight) style['font-color'] = BACKGROUND
  } else if (color && !(luminance(color) < 0.4)) {
    style['font-color'] = color
  }
  if (stroke && !(luminance(stroke) < 0.1)) style.stroke = stroke
  if (width && style.stroke) style['stroke-width'] = MARK_WIDTH
  if (dash && dash !== '0') style['stroke-dash'] = 4
  return style
}

export const attributeLines = attributes =>
  Object.entries(attributes).map(([name, value]) => `${name}: ${typeof value === 'string' ? quoted(value) : value}`)

export const styleLines = style => attributeLines(Object.fromEntries(Object.entries(style).map(([name, value]) => [`style.${name}`, value])))

const linearChannel = value => (value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4)

const contrast = (...colors) => {
  const [dark, light] = colors.map(color => {
    const [red, green, blue] = color.match(/[0-9a-f]{2}/gi).map(channel => linearChannel(parseInt(channel, 16) / 255))
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue
  }).sort((left, right) => left - right)
  return (light + 0.05) / (dark + 0.05)
}

/** The header is filled with the color of the border, so a border color is more important than a fill. */
const tableStyle = ({ fill, stroke, color, 'stroke-dasharray': dash }) => {
  const isVisible = candidate => candidate && contrast(candidate, BACKGROUND) > 1.5
  const header = [stroke, fill].map(toHex).find(isVisible) ?? HEADER
  const isReadable = candidate => candidate && contrast(candidate, header) > 3
  const text = [toHex(color)].find(isReadable) ?? (contrast(BACKGROUND, header) > contrast(FOREGROUND, header) ? BACKGROUND : FOREGROUND)
  // In a table, `stroke` is the background of the rows.
  const style = { 'font-size': 16, fill: header, stroke: BACKGROUND, 'font-color': text }
  if (dash && dash !== '0') style['stroke-dash'] = 4
  return style
}

const toHex = color => (color && !['none', 'transparent'].includes(color) ? Bun.color(color, 'hex') : null)

const tableLines = (rows, style) => {
  const keys = new Set()
  // D2 merges rows with the same name, also if only the case differs.
  const uniqueName = name => {
    let key = name
    while (keys.has(key.toLowerCase())) key += INVISIBLE
    keys.add(key.toLowerCase())
    return key
  }
  // D2 shortens these words.
  const markerText = marker => (/^(primary.key|foreign.key|unique)$/i.test(marker) ? marker + INVISIBLE : marker)
  return [
    'shape: sql-table',
    ...styleLines(tableStyle(style)),
    ...rows.map(([name, type = '', marker = '']) =>
      `${quoted(uniqueName(name))}: ${quoted(type)}${marker ? ` { constraint: ${quoted(markerText(marker))} }` : ''}`),
  ]
}

/** Heads with a filling. Other names are shapes of D2, and `arrow` is the default one. */
const HEADS = {
  'open-arrow': ['shape: arrow'],
  'hollow-triangle': ['shape: triangle', 'style.filled: false'],
  'hollow-diamond': ['shape: diamond', 'style.filled: false'],
  'filled-diamond': ['shape: diamond', 'style.filled: true'],
}

export const edgeLine = (graph, edge, paths) => {
  const style = shapeStyle({ ...graph.defaultLinkStyle, ...edge.style, fill: null })
  if (edge.isDotted) style['stroke-dash'] ??= 4
  if (edge.isThick) style['stroke-width'] = 4
  if (edge.isInvisible) style.opacity = 0
  const heads = [['source-arrowhead', edge.startHead, edge.startLabel], ['target-arrowhead', edge.endHead, edge.endLabel]]
    .flatMap(([side, head, label]) => [
      ...(label ? [`${side}: ${quoted(label)}`] : []),
      ...(head && head !== 'arrow' ? (HEADS[head] ?? [`shape: ${head}`]).map(line => `${side}.${line}`) : []),
    ])
  const arrow = edge.startHead ? (edge.endHead ? '<->' : '<-') : edge.endHead ? '->' : '--'
  const label = edge.label ? `: ${quoted(edge.label)}` : ''
  return `${paths.get(edge.source)} ${arrow} ${paths.get(edge.target)}${label} { ${[...styleLines(style), ...heads].join('; ')} }`
}

export const toD2 = (graph, title, { isTurned = false, legendPosition = 'bottom-right' } = {}) => {
  if (graph.openGroups.length) throw new UnsupportedSyntax(`${graph.openGroups.at(-1).id} has no end`)
  // A state or a node can be mentioned before the group with the same id starts.
  for (const id of graph.groups.keys()) {
    const mentioned = graph.nodes.get(id)
    if (mentioned?.parent) graph.setParent(id, graph.groups.get(id), mentioned.parent)
    if (mentioned?.isDescribed) graph.groups.get(id).label = mentioned.label
    graph.nodes.delete(id)
  }
  const keys = new Map([...graph.groups.keys(), ...graph.nodes.keys()].map((id, index) => [id, `n${index}`]))
  const paths = new Map()
  const isInLegend = id => (graph.nodes.get(id) ?? graph.groups.get(id))?.parent === LEGEND_ID

  const direction = isTurned ? TURNED[graph.direction] : graph.direction
  // The arrows of a vertical diagram enter a frame at the top, and would cross a title in the middle.
  const frameLines = ['down', 'up'].includes(direction) ? ['label.near: top-left'] : []
  const lines = [`direction: ${direction}`, ...attributeLines(graph.attributes), ...titleLines(title)]
  const emitMembers = (parent, prefix) => {
    for (const [id, group] of graph.groups) {
      if (group.parent !== parent) continue
      paths.set(id, prefix + keys.get(id))
      lines.push(`${keys.get(id)}: ${quoted(group.label)} {`, ...styleLines({ ...FRAME, ...shapeStyle(graph.styleOf(id)) }))
      lines.push(...(id === LEGEND_ID ? [`near: ${legendPosition}`, 'grid-rows: 1', 'grid-gap: 8'] : frameLines), ...attributeLines(group.attributes ?? {}))
      emitMembers(id, `${paths.get(id)}.`)
      lines.push('}')
    }
    for (const [id, node] of graph.nodes) {
      if (node.parent !== parent) continue
      paths.set(id, prefix + keys.get(id))
      const legendLines = isInLegend(id) ? ['style.font-size: 16', 'height: 38'] : []
      const contentLines = node.rows
        ? tableLines(node.rows, graph.styleOf(id))
        : [...attributeLines(node.attributes), ...styleLines(shapeStyle(graph.styleOf(id)))]
      lines.push(`${keys.get(id)}: ${quoted(node.label)} {`, ...contentLines, ...legendLines, '}')
    }
  }
  emitMembers(undefined, '')
  for (const edge of graph.edges) {
    const isLegendOrder = edge.isInvisible && isInLegend(edge.source) && isInLegend(edge.target)
    if (!isLegendOrder) lines.push(edgeLine(graph, edge, paths))
  }
  return lines.join('\n')
}
