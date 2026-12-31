// Flowcharts and state diagrams: Mermaid source to D2 source.

import { BACKGROUND, UnsupportedSyntax, isInvisibleText, labelText, parseStatements, styleProperties } from './mermaid-source.mjs'
import { quoted, titleLines } from './d2-source.mjs'

const LEGEND_ID = 'legend'
const TURNED = { right: 'down', left: 'down', down: 'right', up: 'right' }
const DIRECTIONS = { LR: 'right', RL: 'left', BT: 'up', TB: 'down', TD: 'down' }
const FRAME = { 'font-size': 18, fill: '#21222c', stroke: '#6272a4' }
const MARK_WIDTH = 3
const PURPLE = '#bd93f9'

class Graph {
  direction = 'down'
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

const splitIds = text => text.split(',').map(id => id.trim()).filter(Boolean)

/** Returns false if the statement is not about styling. */
const parseStyling = (graph, text) => {
  const [, keyword, targets, rest] = /^(classDef|class|style)\s+([^\s,]+(?:\s*,\s*[^\s,]+)*)\s+(.+?);?$/.exec(text) ?? []
  if (!keyword) return false
  if (keyword === 'classDef') graph.defineClass(splitIds(targets), styleProperties(rest))
  if (keyword === 'class') graph.addClass(splitIds(targets), rest)
  if (keyword === 'style') graph.addStyle(splitIds(targets), styleProperties(rest))
  return true
}

// ---- Flowchart ----

const ID = /(?:[\p{L}\p{N}_]|[-./](?=[\p{L}\p{N}_]))+/uy
const LINK = /([xo<])?(?:(--+|==+)([-=xo>])|-?(\.+)-([xo>])?|(~~~+))(?![-=.~>])/y
const LABELED_LINK = /([xo<])?(--|==|-\.)\s*((?:"[^"]*"|[^"|])+?)\s*(?:(--+|==+)([-=xo>])|\.+-([xo>])?)(?=[\s\p{L}\p{N}_])/uy
const PIPE_LABEL = /\s*\|\s*("[^"]*"|[^"|]*)\s*\|/y
const CLASS_SUFFIX = /:::([\w-]+)/y
const SPACE = /\s*/y

const SHAPES = [
  ['(((', ')))', { shape: 'circle', 'style.double-border': true }],
  ['((', '))', { shape: 'circle' }],
  ['([', '])', { 'style.border-radius': 99 }],
  ['[(', ')]', { shape: 'cylinder' }],
  ['[[', ']]', { 'style.double-border': true }],
  ['[/', '/]', { shape: 'parallelogram' }],
  ['{{', '}}', { shape: 'hexagon' }],
  ['(', ')', { 'style.border-radius': 8 }],
  ['[', ']', {}],
  ['{', '}', { shape: 'diamond' }],
]

/** Mermaid rejects brackets in text without quotes, so they must not pass here. */
const unquoted = raw => {
  const text = raw.trim()
  const inner = /^"([^"]*)"$/.exec(text)
  if (inner) return labelText(inner[1])
  if (/["()[\]{}]/.test(text)) throw new UnsupportedSyntax('text with brackets needs quotes')
  return labelText(text)
}

class Cursor {
  position = 0
  constructor(text) {
    this.text = text
  }
  take(pattern) {
    pattern.lastIndex = this.position
    const match = pattern.exec(this.text)
    if (match) this.position = pattern.lastIndex
    return match
  }
  takeText(text) {
    if (!this.text.startsWith(text, this.position)) return false
    this.position += text.length
    return true
  }
  takeUntil(close) {
    const isQuoted = /^\s*"/.test(this.text.slice(this.position))
    const from = isQuoted ? this.text.indexOf('"', this.text.indexOf('"', this.position) + 1) : this.position
    const end = this.text.indexOf(close, from)
    if (end < 0) throw new UnsupportedSyntax(`no ${close}`)
    const taken = this.text.slice(this.position, end)
    this.position = end + close.length
    return taken
  }
  get isAtEnd() {
    return this.position >= this.text.length
  }
}

const parseNode = (graph, cursor) => {
  const id = cursor.take(ID)?.[0]
  if (!id || id === 'end') throw new UnsupportedSyntax('expected a node')
  const shape = SHAPES.find(([open]) => cursor.takeText(open))
  if (shape) graph.define(id, unquoted(cursor.takeUntil(shape[1])), shape[2])
  else graph.mention(id)
  const className = cursor.take(CLASS_SUFFIX)?.[1]
  if (className) graph.addClass([id], className)
  cursor.take(SPACE)
  return id
}

const parseNodes = (graph, cursor) => {
  const ids = [parseNode(graph, cursor)]
  while (cursor.takeText('&')) {
    if (!/\s&$/.test(cursor.text.slice(0, cursor.position))) throw new UnsupportedSyntax('& needs a space before it')
    cursor.take(SPACE)
    ids.push(parseNode(graph, cursor))
  }
  return ids
}

const HEADS = { '<': 'arrow', '>': 'arrow', x: 'cross', o: 'circle' }

const parseLink = cursor => {
  const plain = cursor.take(LINK)
  if (plain) {
    const [, start, line, lineEnd, dots, dotsEnd, invisible] = plain
    const label = cursor.take(PIPE_LABEL)?.[1]
    return {
      label: label ? unquoted(label) : '',
      isDotted: Boolean(dots),
      isThick: Boolean(line?.startsWith('=')),
      isInvisible: Boolean(invisible),
      startHead: HEADS[start],
      endHead: HEADS[lineEnd ?? dotsEnd],
    }
  }
  const labeled = cursor.take(LABELED_LINK)
  if (!labeled) throw new UnsupportedSyntax('expected a link')
  const [, start, open, text, , lineEnd, dotsEnd] = labeled
  return {
    label: unquoted(text),
    isDotted: open === '-.',
    isThick: open === '==',
    startHead: HEADS[start],
    endHead: HEADS[lineEnd ?? dotsEnd],
  }
}

const parseChain = (graph, text) => {
  const cursor = new Cursor(text)
  while (!cursor.isAtEnd) {
    let sources = parseNodes(graph, cursor)
    while (!cursor.isAtEnd && !cursor.takeText(';')) {
      const link = parseLink(cursor)
      cursor.take(SPACE)
      const targets = parseNodes(graph, cursor)
      for (const source of sources) for (const target of targets) graph.edges.push({ ...link, source, target })
      sources = targets
    }
    cursor.take(SPACE)
  }
}

const parseSubgraph = (graph, rest) => {
  const [, id, label] = /^([^\s"[\]]+)\s*\[(.+)\]$/.exec(rest) ?? []
  if (id) return graph.open(id, unquoted(label))
  if (/^("[^"]*"|[^"[\]():]+)$/.test(rest)) return graph.open(rest.replace(/"/g, ''), unquoted(rest))
  throw new UnsupportedSyntax()
}

const parseLinkStyle = (graph, targets, properties) => {
  if (targets === 'default') {
    graph.defaultLinkStyle = { ...graph.defaultLinkStyle, ...properties }
    return
  }
  for (const index of splitIds(targets).map(Number)) {
    const edge = graph.edges[index]
    if (!edge) throw new UnsupportedSyntax(`there is no link ${index}`)
    edge.style = { ...edge.style, ...properties }
  }
}

const parseFlowchart = statements => {
  const graph = new Graph()
  const linkStyles = []
  const [header, ...body] = statements
  parseStatements([header], text => {
    const [, direction, rest] = /^(?:graph|flowchart)(?:-elk)?(?:\s+(LR|RL|BT|TB|TD))?\s*(;.*)?$/.exec(text) ?? []
    if (!direction && !/^(graph|flowchart)(-elk)?;?$/.test(text)) throw new UnsupportedSyntax()
    graph.direction = DIRECTIONS[direction ?? 'TB']
    if (rest && rest !== ';') parseChain(graph, rest.slice(1).trim())
  })
  parseStatements(body, text => {
    if (/^end;?$/.test(text)) return graph.close()
    if (/^subgraph(\s|$)/.test(text)) return parseSubgraph(graph, text.slice(8).trim().replace(/;$/, ''))
    if (isInvisibleText(text) || /^click\s/.test(text)) return
    // D2 with ELK has one direction for the whole picture.
    if (graph.openGroups.length && /^direction\s+(LR|RL|BT|TB|TD);?$/.test(text)) return
    const [, targets, style] = /^linkStyle\s+(default|\d+(?:\s*,\s*\d+)*)\s+(.+)$/.exec(text) ?? []
    if (targets) return linkStyles.push({ targets, style, text })
    if (!parseStyling(graph, text)) parseChain(graph, text)
  })
  for (const { targets, style } of linkStyles) parseLinkStyle(graph, targets, styleProperties(style))
  return graph
}

// ---- State diagram ----

const TRANSITION = new RegExp(String.raw`^(\[\*\]|[\p{L}\p{N}_.]+)(?::::([\w-]+))?\s*-->\s*(\[\*\]|[\p{L}\p{N}_.]+)(?::::([\w-]+))?(?:\s*:\s*(.+))?$`, 'u')
const STATE_NODE = { 'style.border-radius': 8 }
const DOT = { shape: 'circle', width: 24, height: 24, 'style.stroke': PURPLE }
const START = { ...DOT, 'style.fill': PURPLE }
const END = { ...DOT, 'style.fill': BACKGROUND, 'style.double-border': true }
const BAR = { width: 90, height: 10, 'style.fill': PURPLE }
const PSEUDO_STATES = {
  choice: { shape: 'diamond', width: 36, height: 36 },
  fork: BAR,
  join: BAR,
}

const parseStateDiagram = statements => {
  const graph = new Graph()
  graph.hasExclusiveGroups = true
  let openNote = null

  const state = (id, className) => {
    if (!graph.nodes.has(id)) graph.define(id, labelText(id), STATE_NODE)
    else graph.mention(id)
    if (className) graph.addClass([id], className)
    return id
  }
  const endpoint = (id, className, dot, name) => {
    if (id !== '[*]') return state(id, className)
    const dotId = `[*] ${name} ${graph.openGroups.at(-1)?.id ?? ''}`
    graph.define(dotId, '', dot)
    return dotId
  }
  const describe = (id, text) => {
    const node = graph.nodes.get(state(id))
    node.label = node.isDescribed ? `${node.label}\n${labelText(text)}` : labelText(text)
    node.isDescribed = true
  }
  const addNote = (id, text) => {
    const noteId = `note ${graph.nodes.size}`
    graph.define(noteId, labelText(text), { shape: 'page' })
    graph.edges.push({ source: state(id), target: noteId, label: '', isDotted: true })
  }

  const [header, ...body] = statements
  parseStatements([header], text => {
    if (!/^stateDiagram(-v2)?$/.test(text)) throw new UnsupportedSyntax()
  })
  parseStatements(body, text => {
    if (openNote) {
      if (text !== 'end note') return openNote.lines.push(text)
      addNote(openNote.id, openNote.lines.join('<br>'))
      openNote = null
      return
    }
    if (isInvisibleText(text) || text === 'hide empty description' || /^scale\s+\d+/.test(text)) return
    if (text === '}') return graph.close()

    const [, direction] = /^direction\s+(LR|RL|BT|TB|TD)$/.exec(text) ?? []
    if (direction) {
      if (!graph.openGroups.length) graph.direction = DIRECTIONS[direction]
      return
    }
    const [, noteId, noteText] = /^note\s+(?:right|left)\s+of\s+(\S+?)(?:\s*:\s*(.+))?$/i.exec(text) ?? []
    if (noteId) {
      if (noteText) addNote(noteId, noteText)
      else openNote = { id: noteId, lines: [] }
      return
    }
    const [, name, id, pseudo, brace] =
      /^state\s+(?:"([^"]*)"\s+as\s+)?([\p{L}\p{N}_.]+)\s*(?:<<(choice|fork|join)>>)?\s*(\{)?$/u.exec(text) ?? []
    if (id) {
      if (brace) return graph.open(id, labelText(name ?? id))
      if (pseudo) return graph.define(id, '', PSEUDO_STATES[pseudo])
      return name ? describe(id, name) : void state(id)
    }
    const transition = TRANSITION.exec(text)
    if (transition) {
      const [, source, sourceClass, target, targetClass, label] = transition
      graph.edges.push({
        source: endpoint(source, sourceClass, START, 'start'),
        target: endpoint(target, targetClass, END, 'end'),
        label: label ? labelText(label) : '',
        endHead: 'arrow',
      })
      return
    }
    if (parseStyling(graph, text)) return
    const [, describedId, description] = /^([\p{L}\p{N}_.]+)\s*:\s*([^:].*)$/u.exec(text) ?? []
    if (describedId) return describe(describedId, description)
    const [, plainId, className] = /^([\p{L}\p{N}_.]+)(?::::([\w-]+))?$/u.exec(text) ?? []
    if (!plainId) throw new UnsupportedSyntax()
    state(plainId, className)
  })
  if (openNote) throw new UnsupportedSyntax(`the note of ${openNote.id} has no end`)
  return graph
}

// ---- D2 ----

const luminance = color => {
  const hex = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(color)?.[1]
  if (!hex) return null
  const channels = hex.length === 3 ? [...hex].map(digit => digit + digit) : hex.match(/../g)
  const [red, green, blue] = channels.map(channel => parseInt(channel, 16) / 255)
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue
}

/** Styles that Mermaid sources set for light pages must stay readable on the dark background. */
const shapeStyle = ({ fill, stroke, color, 'stroke-width': width, 'stroke-dasharray': dash }) => {
  const isColor = value => value && !['none', 'transparent'].includes(value)
  const style = {}
  if (isColor(fill)) {
    style.fill = fill
    const isLight = luminance(fill) > 0.5
    const isReadable = color && Math.abs((luminance(color) ?? 0.5) - (luminance(fill) ?? 0.5)) > 0.35
    if (isReadable) style['font-color'] = color
    else if (isLight) style['font-color'] = BACKGROUND
  } else if (isColor(color) && !(luminance(color) < 0.4)) {
    style['font-color'] = color
  }
  if (isColor(stroke) && !(luminance(stroke) < 0.1)) style.stroke = stroke
  if (width && style.stroke) style['stroke-width'] = MARK_WIDTH
  if (dash && dash !== '0') style['stroke-dash'] = 4
  return style
}

const attributeLines = attributes =>
  Object.entries(attributes).map(([name, value]) => `${name}: ${typeof value === 'string' ? quoted(value) : value}`)

const styleLines = style => attributeLines(Object.fromEntries(Object.entries(style).map(([name, value]) => [`style.${name}`, value])))

const edgeLine = (graph, edge, paths) => {
  const { fill, 'font-color': fontColor, ...style } = shapeStyle({ ...graph.defaultLinkStyle, ...edge.style })
  if (edge.isDotted) style['stroke-dash'] ??= 4
  if (edge.isThick) style['stroke-width'] = 4
  if (edge.isInvisible) style.opacity = 0
  const heads = [['source-arrowhead', edge.startHead], ['target-arrowhead', edge.endHead]]
    .filter(([, head]) => head && head !== 'arrow')
    .map(([side, head]) => `${side}.shape: ${head}`)
  const arrow = edge.startHead ? (edge.endHead ? '<->' : '<-') : edge.endHead ? '->' : '--'
  const label = edge.label ? `: ${quoted(edge.label)}` : ''
  return `${paths.get(edge.source)} ${arrow} ${paths.get(edge.target)}${label} { ${[...styleLines(style), ...heads].join('; ')} }`
}

const toD2 = (graph, title, { isTurned = false, legendPosition = 'bottom-right' } = {}) => {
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
  const lines = [`direction: ${direction}`, ...titleLines(title)]
  const emitMembers = (parent, prefix) => {
    for (const [id, group] of graph.groups) {
      if (group.parent !== parent) continue
      paths.set(id, prefix + keys.get(id))
      lines.push(`${keys.get(id)}: ${quoted(group.label)} {`, ...styleLines({ ...FRAME, ...shapeStyle(graph.styleOf(id)) }))
      lines.push(...(id === LEGEND_ID ? [`near: ${legendPosition}`, 'grid-rows: 1', 'grid-gap: 8'] : frameLines))
      emitMembers(id, `${paths.get(id)}.`)
      lines.push('}')
    }
    for (const [id, node] of graph.nodes) {
      if (node.parent !== parent) continue
      paths.set(id, prefix + keys.get(id))
      const legendLines = isInLegend(id) ? ['style.font-size: 16', 'height: 38'] : []
      const style = shapeStyle(graph.styleOf(id))
      lines.push(`${keys.get(id)}: ${quoted(node.label)} {`, ...attributeLines(node.attributes), ...styleLines(style), ...legendLines, '}')
    }
  }
  emitMembers(undefined, '')
  for (const edge of graph.edges) {
    const isLegendOrder = edge.isInvisible && isInLegend(edge.source) && isInLegend(edge.target)
    if (!isLegendOrder) lines.push(edgeLine(graph, edge, paths))
  }
  return lines.join('\n')
}

export const flowchartToD2 = ({ title, statements }, layout) => toD2(parseFlowchart(statements), title, layout)
export const stateDiagramToD2 = ({ title, statements }, layout) => toD2(parseStateDiagram(statements), title, layout)
