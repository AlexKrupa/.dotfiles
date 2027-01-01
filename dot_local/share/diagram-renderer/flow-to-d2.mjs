// Swimlanes, agent flows, and use cases: parsed Mermaid diagrams to D2 source.
//
// The three parsers give the same form of nodes and lines with `getData`.

import { DIRECTIONS, Graph, toD2 } from './d2-graph.mjs'
import { checkDirections, parseMermaid, restoreEntities } from './mermaid-parser.mjs'
import { UnsupportedSyntax, labelText, singleLineText, styleProperties } from './mermaid-source.mjs'

const ROUNDED = { 'style.border-radius': 8 }
const DOUBLE = { 'style.double-border': true }
const CYLINDER = { shape: 'cylinder' }
const CIRCLE = { shape: 'circle' }
const DIAMOND = { shape: 'diamond' }
const HEXAGON = { shape: 'hexagon' }
const OVAL = { shape: 'oval' }
const PARALLELOGRAM = { shape: 'parallelogram' }
const STADIUM = { 'style.border-radius': 99 }
const DOCUMENT = { shape: 'document' }
const PERSON = { shape: 'c4-person' }

/** The names are the ones that the parsers give, and the ones of `@{ shape: ... }`. */
const SHAPES = {
  squareRect: {}, rect: {}, rectangle: {}, process: {}, proc: {},
  roundedRect: ROUNDED, rounded: ROUNDED, event: ROUNDED,
  stadium: STADIUM, terminal: STADIUM, pill: STADIUM,
  subroutine: DOUBLE, subprocess: DOUBLE, subproc: DOUBLE, 'framed-rectangle': DOUBLE, 'fr-rect': DOUBLE,
  collapsedGroup: DOUBLE,
  cylinder: CYLINDER, cyl: CYLINDER, database: CYLINDER, db: CYLINDER,
  circle: CIRCLE, circ: CIRCLE,
  doublecircle: { ...CIRCLE, ...DOUBLE }, 'dbl-circ': { ...CIRCLE, ...DOUBLE }, 'double-circle': { ...CIRCLE, ...DOUBLE },
  ellipse: OVAL, usecaseEllipse: OVAL, usecaseBusiness: { ...OVAL, ...DOUBLE },
  diamond: DIAMOND, diam: DIAMOND, decision: DIAMOND, question: DIAMOND,
  hexagon: HEXAGON, hex: HEXAGON, prepare: HEXAGON,
  lean_right: PARALLELOGRAM, 'lean-right': PARALLELOGRAM, 'lean-r': PARALLELOGRAM, 'in-out': PARALLELOGRAM,
  doc: DOCUMENT, document: DOCUMENT, 'lin-doc': DOCUMENT, 'lined-document': DOCUMENT,
  note: { shape: 'page' },
  usecaseActor: PERSON, usecaseActorHollow: PERSON, usecaseActorAwesome: PERSON,
}
const HEADS = {
  none: undefined,
  arrow_open: undefined,
  arrow_point: 'arrow',
  arrow_circle: 'circle',
  arrow_cross: 'cross',
  extension: 'hollow-triangle',
}

const nameIn = (names, name, kind) => {
  if (!(name in names)) throw new UnsupportedSyntax(`${kind} ${name}`)
  return names[name]
}

const MARKDOWN = /(\*\*?|`)(?=\S).*?\S?\1|(?<!\w)(__?)(?=\S).*?\S?\2(?!\w)/

const textOf = ({ label = '', labelType }) => {
  const text = restoreEntities(label)
  if (labelType === 'markdown' && MARKDOWN.test(text)) throw new UnsupportedSyntax(`formatted text: ${text}`)
  return text
}

const propertiesOf = styles => styleProperties(styles.flat().filter(Boolean).join(','))

/** An agent flow says the kind of a node in a class. Its parser gives an input no shape. */
const shapeOf = ({ shape, cssClasses = '' }) =>
  (/\baf-kind-input\b/.test(cssClasses) ? PARALLELOGRAM : nameIn(SHAPES, shape, 'shape'))

const contentOf = node => {
  if (node.icon || node.img) throw new UnsupportedSyntax('icon')
  const stereotype = node.stereotype ? `«${singleLineText(restoreEntities(node.stereotype))}»` : ''
  const name = textOf(node)
  if (node.jsonRows) {
    return { label: singleLineText(name), rows: node.jsonRows.map(({ key, value }) => [key, value].map(cell => singleLineText(restoreEntities(cell)))) }
  }
  return { label: [stereotype, labelText(name)].filter(Boolean).join('\n'), attributes: shapeOf(node) }
}

const lineOf = edge => ({
  source: edge.start,
  target: edge.end,
  label: edge.relationshipType && ['include', 'extend'].includes(edge.relationshipType) ? `«${edge.label}»` : labelText(textOf(edge)),
  isDotted: edge.pattern === 'dotted',
  isThick: edge.pattern === 'thick',
  isInvisible: edge.pattern === 'invisible',
  startHead: nameIn(HEADS, edge.arrowTypeStart, 'arrow'),
  endHead: nameIn(HEADS, edge.arrowTypeEnd, 'arrow'),
  style: propertiesOf([edge.cssCompiledStyles, edge.style]),
})

/** Frames in the order of the source, each one after its parent. */
const sortedFrames = nodes => {
  const frames = nodes.filter(({ isGroup }) => isGroup).sort((left, right) => left.colorIndex - right.colorIndex)
  const sorted = new Set()
  const add = frame => {
    if (!frame || sorted.has(frame)) return
    add(frames.find(({ id }) => id === frame.parentId))
    sorted.add(frame)
  }
  frames.forEach(add)
  return [...sorted]
}

const addStyles = (graph, nodes) => {
  for (const { id, cssCompiledStyles, cssStyles } of nodes) graph.addStyle([id], propertiesOf([cssCompiledStyles, cssStyles]))
}

const flowGraph = ({ nodes, edges }, direction) => {
  const graph = new Graph()
  graph.direction = DIRECTIONS[direction ?? 'TB']
  for (const frame of sortedFrames(nodes)) graph.addGroup(frame.id, singleLineText(textOf(frame)), frame.parentId)
  for (const node of nodes) if (!node.isGroup) graph.addNode(node.id, { ...contentOf(node), parent: node.parentId })
  addStyles(graph, nodes)
  for (const edge of edges) graph.addEdge(lineOf(edge))
  return graph
}

// ---- Swimlanes ----

const REST = 'rest'
const INVISIBLE = { 'style.fill': 'transparent', 'style.stroke': 'transparent' }

/** The position of each node in the flow. Lines that go back do not count. */
const ranksOf = (ids, edges) => {
  const targets = Map.groupBy(edges, ({ source }) => source)
  const ranks = new Map()
  const order = []
  const states = new Map()
  const forward = []
  const visit = id => {
    states.set(id, 'open')
    for (const edge of targets.get(id) ?? []) {
      if (states.get(edge.target) === 'open') continue
      forward.push(edge)
      if (!states.has(edge.target)) visit(edge.target)
    }
    states.set(id, 'done')
    order.unshift(id)
  }
  // A node with no line to it starts the flow.
  const isTarget = new Set(edges.map(({ target }) => target))
  for (const id of [...ids.filter(id => !isTarget.has(id)), ...ids]) if (!states.has(id)) visit(id)
  const sources = Map.groupBy(forward, ({ target }) => target)
  for (const id of order) ranks.set(id, Math.max(0, ...(sources.get(id) ?? []).map(({ source }) => ranks.get(source) + 1)))
  return ranks
}

const LINE_HEIGHT = 20
const CHARACTER = { box: 9.5, line: 8 }

const textSize = (text, characterWidth) => {
  const rows = text.split('\n')
  return { width: Math.max(...rows.map(row => row.length)) * characterWidth, height: rows.length * LINE_HEIGHT }
}

/** D2 does not align the cells of different grids, so all lanes get cells with the same size. */
const boxSize = ({ label, attributes: { shape } }) => {
  const { width, height } = textSize(label, CHARACTER.box)
  const size = {
    diamond: { width: width * 1.5 + 40, height: height * 2 + 50 },
    circle: { width: Math.max(width, height) + 50, height: Math.max(width, height) + 50 },
    cylinder: { width: width + 40, height: height + 80 },
    hexagon: { width: width * 1.4 + 40, height: height + 50 },
    parallelogram: { width: width + 90, height: height + 40 },
    oval: { width: width * 1.3 + 40, height: height * 1.5 + 30 },
  }[shape] ?? { width: width + 40, height: height + 40 }
  return { width: Math.ceil(size.width), height: Math.ceil(size.height) }
}

/** A lane is a grid: one axis is the flow, and the other one has the nodes of the same rank. */
const addLane = (graph, lane, { members, ranks, lengths, flow, gap, contents }) => {
  const isRow = flow === 'row'
  const ranked = lengths.map((_, rank) => members.filter(id => ranks.get(id) === rank))
  const trackCount = Math.max(1, ...ranked.map(ids => ids.length))
  const counts = isRow ? { 'grid-rows': trackCount, 'grid-columns': lengths.length } : { 'grid-rows': lengths.length, 'grid-columns': trackCount }
  graph.addGroup(lane.id, lane.label, undefined, {
    ...counts,
    [isRow ? 'horizontal-gap' : 'vertical-gap']: gap,
    [isRow ? 'vertical-gap' : 'horizontal-gap']: 30,
    'label.near': 'top-left',
    ...(lane.id === REST ? INVISIBLE : {}),
  })
  const addCell = (rank, track) => {
    const id = ranked[rank][track]
    const size = id === undefined ? { width: 60, height: 40 } : boxSize(contents.get(id))
    size[isRow ? 'width' : 'height'] = lengths[rank]
    if (id === undefined) return graph.addNode(`${lane.id} ${rank} ${track}`, { label: '', attributes: { ...size, 'style.opacity': 0 }, parent: lane.id })
    const { label, attributes } = contents.get(id)
    graph.addNode(id, { label, attributes: { ...attributes, ...size }, parent: lane.id })
  }
  // D2 fills a grid row by row.
  const [outer, inner] = isRow ? [trackCount, lengths.length] : [lengths.length, trackCount]
  for (let row = 0; row < outer; row++) {
    for (let column = 0; column < inner; column++) addCell(...(isRow ? [column, row] : [row, column]))
  }
}

const laneGraph = ({ nodes, edges }, flow, isReversed) => {
  const graph = new Graph()
  const frames = sortedFrames(nodes)
  const boxes = nodes.filter(({ isGroup }) => !isGroup)
  const contents = new Map(boxes.map(node => [node.id, contentOf(node)]))
  const lines = edges.map(lineOf)
  const ranks = ranksOf([...contents.keys()], lines)
  const lastRank = Math.max(0, ...ranks.values())
  if (isReversed) for (const [id, rank] of ranks) ranks.set(id, lastRank - rank)

  const side = flow === 'row' ? 'width' : 'height'
  const lengths = Array.from({ length: lastRank + 1 }, (_, rank) =>
    Math.max(40, ...[...contents].filter(([id]) => ranks.get(id) === rank).map(([, content]) => boxSize(content)[side])))
  const laneOf = new Map(boxes.map(({ id, parentId }) => [id, parentId]))
  const inLane = lines.filter(({ label, source, target }) => label && laneOf.get(source) === laneOf.get(target))
  const gap = Math.max(60, ...inLane.map(({ label }) => Math.ceil(textSize(label, CHARACTER.line)[side]) + 50))
  const lanes = frames.map(({ id, ...frame }) => ({ id, label: singleLineText(textOf(frame)) }))
  const membersOf = laneId => boxes.filter(({ parentId }) => parentId === laneId).map(({ id }) => id)

  const shared = { ranks, lengths, flow, gap, contents }
  for (const lane of lanes) addLane(graph, lane, { ...shared, members: membersOf(lane.id) })
  const rest = membersOf(undefined)
  if (rest.length) addLane(graph, { id: REST, label: '' }, { ...shared, members: rest })
  graph.attributes = { [flow === 'row' ? 'grid-columns' : 'grid-rows']: 1, 'grid-gap': 12 }
  addStyles(graph, nodes)
  for (const line of lines) graph.addEdge(line)
  return graph
}

/** A frame in a lane, or a line to a lane, does not fit in the grid. */
const hasPlainLanes = ({ nodes, edges }) => {
  const frames = new Set(nodes.filter(({ isGroup }) => isGroup).map(({ id }) => id))
  return frames.size > 0 && nodes.every(({ isGroup, parentId }) => !isGroup || !parentId)
    && !frames.has(REST) && edges.every(({ start, end }) => !frames.has(start) && !frames.has(end))
}

export const swimlaneToD2 = ({ db, title }, layout = {}) => {
  const data = db.getData()
  const direction = db.getDirection() ?? 'TB'
  if (!hasPlainLanes(data)) return toD2(flowGraph(data, direction), title, layout)
  const isRow = ['LR', 'RL'].includes(direction) !== Boolean(layout.isTurned)
  return toD2(laneGraph(data, isRow ? 'row' : 'column', ['RL', 'BT'].includes(direction)), title, { ...layout, isTurned: false })
}

export const readFlow = async source => {
  checkDirections(source)
  return parseMermaid(source)
}

export const flowToD2 = ({ db, title }, layout) => toD2(flowGraph(db.getData(), db.getDirection()), title, layout)
