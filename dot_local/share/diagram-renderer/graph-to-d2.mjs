// Flowcharts and state diagrams: Mermaid source to D2 source.

import { UnsupportedSyntax, isInvisibleText, labelText, parseStatements, styleProperties } from './mermaid-source.mjs'
import { DIRECTIONS, Graph, toD2 } from './d2-graph.mjs'
import { colors } from './theme.mjs'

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
const dotOf = fill => ({ shape: 'circle', width: 24, height: 24, 'style.stroke': colors().line, 'style.fill': fill })
const startDot = () => dotOf(colors().line)
const endDot = () => ({ ...dotOf(colors().background), 'style.double-border': true })
const pseudoState = type =>
  (type === 'choice' ? { shape: 'diamond', width: 36, height: 36 } : { width: 90, height: 10, 'style.fill': colors().line })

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
      if (pseudo) return graph.define(id, '', pseudoState(pseudo))
      return name ? describe(id, name) : void state(id)
    }
    const transition = TRANSITION.exec(text)
    if (transition) {
      const [, source, sourceClass, target, targetClass, label] = transition
      graph.edges.push({
        source: endpoint(source, sourceClass, startDot(), 'start'),
        target: endpoint(target, targetClass, endDot(), 'end'),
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

export const flowchartToD2 = ({ title, statements }, layout) => toD2(parseFlowchart(statements), title, layout)
export const stateDiagramToD2 = ({ title, statements }, layout) => toD2(parseStateDiagram(statements), title, layout)
