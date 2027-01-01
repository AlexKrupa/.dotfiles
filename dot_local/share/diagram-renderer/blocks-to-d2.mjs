// Block and architecture diagrams to D2 grids.

import { PLAIN_TEXT, gridToD2, keepSize, textOf, titleOf } from './d2-grid.mjs'
import { shapeStyle } from './d2-graph.mjs'
import { parseMermaid } from './mermaid-parser.mjs'
import { UnsupportedSyntax, styleProperties } from './mermaid-source.mjs'

// ---- Block ----

const SHAPES = {
  na: {},
  square: {},
  round: { 'style.border-radius': 8 },
  circle: { shape: 'circle' },
  diamond: { shape: 'diamond' },
  hexagon: { shape: 'hexagon' },
  stadium: { 'style.border-radius': 99 },
  subroutine: { 'style.double-border': true },
  rect_left_inv_arrow: { shape: 'step' },
  cylinder: { shape: 'cylinder' },
  doublecircle: { shape: 'circle', 'style.double-border': true },
  lean_right: { shape: 'parallelogram' },
}
const ARROWS = { right: '→', left: '←', up: '↑', down: '↓', x: '↔', y: '↕' }
const HEADS = { arrow_point: 'arrow', arrow_cross: 'cross', arrow_circle: 'circle' }

/** The same places as in Mermaid: a block that does not fit in its row gets only the rest of the row. */
const placeBlocks = (blocks, columnSetting, cellOf) => {
  const widthOf = ({ widthInColumns }) => widthInColumns ?? 1
  const columnCount = columnSetting > 0 ? columnSetting : Math.max(1, blocks.reduce((sum, block) => sum + widthOf(block), 0))
  const rows = [[]]
  for (const block of blocks) {
    if (rows.at(-1).length === columnCount) rows.push([])
    const row = rows.at(-1)
    const width = Math.min(widthOf(block), columnCount - row.length)
    row.push(...Array(width).fill(block.type === 'space' ? null : cellOf(block)))
  }
  return rows
}

export const readBlocks = parseMermaid

export const blocksToD2 = diagram => {
  const { db } = diagram
  const cells = new Map()
  const styleOf = ({ classes = [], styles = [] }) => {
    const ofClass = name => styleProperties((db.getClasses().get(name)?.styles ?? []).join(','))
    return shapeStyle(Object.assign({}, ...['default', ...classes].map(ofClass), styleProperties(styles.join(','))))
  }
  const gridOf = ({ children, columns }, gap) =>
    ({ options: { gap, widths: 'equal' }, rows: placeBlocks(children, columns, cellOf) })
  const arrowCell = ({ label, directions }) => {
    const arrows = directions.map(direction => ARROWS[direction.trim()]).join(' ')
    const text = textOf(label).trim()
    return { label: text ? `${text}\n${arrows}` : arrows, style: { ...PLAIN_TEXT, 'font-size': text ? 24 : 40 } }
  }
  const boxCell = block => {
    const attributes = SHAPES[block.type]
    if (!attributes) throw new UnsupportedSyntax(`the shape ${block.type} of ${block.id}`)
    return { label: textOf(block.label), attributes, style: styleOf(block) }
  }
  function cellOf(block) {
    const cell = block.type === 'composite'
      ? { label: textOf(block.label), style: styleOf(block), grid: gridOf(block, 16) }
      : block.type === 'block_arrow' ? arrowCell(block) : boxCell(block)
    cells.set(block.id, cell)
    return cell
  }
  const grid = gridOf(db.getBlock('root'), 30)
  const edges = db.getEdges().map(({ start, end, label, arrowTypeStart, arrowTypeEnd, thickness, pattern }) => ({
    source: cells.get(start),
    target: cells.get(end),
    label: textOf(label),
    startHead: HEADS[arrowTypeStart],
    endHead: HEADS[arrowTypeEnd],
    isThick: thickness === 'thick',
    isDotted: pattern === 'dotted',
  }))
  return gridToD2({ title: titleOf(diagram), ...grid, edges })
}

// ---- Architecture ----

const ICON_COLOR = '#8be9fd'
const ICON_PATHS = {
  cloud: '<path d="M7 18a4 4 0 0 1-.5-8A5.5 5.5 0 0 1 17 9.5a4.3 4.3 0 0 1 0 8.5z"/>',
  database: '<ellipse cx="12" cy="6" rx="7" ry="3"/><path d="M5 6v12c0 1.7 3 3 7 3s7-1.3 7-3V6M5 12c0 1.7 3 3 7 3s7-1.3 7-3"/>',
  disk: '<rect x="4" y="3" width="16" height="18" rx="2"/><circle cx="12" cy="10" r="4.5"/><circle cx="12" cy="10" r="1"/><path d="M7 18h4"/>',
  internet: '<circle cx="12" cy="12" r="9"/><ellipse cx="12" cy="12" rx="4" ry="9"/><path d="M3 12h18M4.5 7.5h15M4.5 16.5h15"/>',
  server: '<rect x="3" y="4" width="18" height="7" rx="1"/><rect x="3" y="13" width="18" height="7" rx="1"/><path d="M6 7.5h2M6 16.5h2M12 7.5h6M12 16.5h6"/>',
}
const SHAPES_OF_ICONS = { cloud: 'cloud', database: 'cylinder' }

/** The picture is in the source itself, so nothing loads. */
const iconAddress = name => {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="${ICON_COLOR}" stroke-width="1.5" stroke-linecap="round">${ICON_PATHS[name]}</svg>`
  return `data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}`
}

/** The name of an unknown icon stays visible. */
const architectureLabel = ({ title, icon, iconText }) =>
  [textOf(iconText), textOf(title), icon && !ICON_PATHS[icon] ? `(${icon})` : ''].filter(Boolean).join('\n')

const SIDES = { L: [-1, 0], R: [1, 0], T: [0, -1], B: [0, 1] }

/** The step from the first element of a line to the second one, or null if both lines leave at the same side. */
const stepOf = (sourceSide, targetSide) => {
  if (sourceSide === targetSide) return null
  const [source, target] = [SIDES[sourceSide], SIDES[targetSide]]
  return [0, 1].map(axis => Math.sign(source[axis] - target[axis]))
}

/**
 * Returns the position of each item. `steps` has the wanted step between two items. It is exact
 * between two services. Between groups, different services can want different steps.
 */
const placeItems = (items, steps, alignments) => {
  const positions = new Map()
  const isFree = ([x, y]) => ![...positions.values()].some(other => other[0] === x && other[1] === y)
  const place = (item, [x, y], [stepX, stepY]) => {
    for (let distance = 0; ; distance++) {
      // Another item at the same side moves the new one along that side.
      const candidates = stepX && stepY
        ? [[x + stepX * distance, y]]
        : [1, -1].map(sign => (stepX ? [x, y + sign * distance] : [x + sign * distance, y]))
      const free = candidates.find(isFree)
      if (free) return positions.set(item, free)
    }
  }
  const links = steps.flatMap(({ source, target, step: [x, y] }) =>
    [{ from: source, to: target, step: [x, y] }, { from: target, to: source, step: [-x, -y] }])
  const alignedLinks = alignments.flatMap(({ members, step: [x, y] }) =>
    members.slice(1).flatMap((member, index) =>
      [{ from: members[index], to: member, step: [x, y] }, { from: member, to: members[index], step: [-x, -y] }]))
  const nextLink = () => [links, alignedLinks].values()
    .map(candidates => [...positions.keys()].values()
      .map(from => candidates.find(link => link.from === from && !positions.has(link.to))).find(Boolean))
    .find(Boolean)
  for (const item of items) {
    if (positions.has(item)) continue
    // Items without a line to the others start a new area at the right.
    const startColumn = Math.max(-1, ...[...positions.values()].map(([x]) => x)) + 1
    const placed = [...positions]
    positions.clear()
    positions.set(item, [0, 0])
    for (let link = nextLink(); link; link = nextLink()) {
      const [x, y] = positions.get(link.from)
      place(link.to, [x + link.step[0], y + link.step[1]], link.step)
    }
    const left = Math.min(...[...positions.values()].map(([x]) => x))
    const top = Math.min(...[...positions.values()].map(([, y]) => y))
    const area = [...positions].map(([member, [x, y]]) => [member, [x - left + startColumn, y - top]])
    positions.clear()
    for (const [member, position] of [...placed, ...area]) positions.set(member, position)
  }
  for (const { source, target, step } of steps.filter(({ isExact }) => isExact)) {
    const isKept = step.every((direction, axis) => direction === 0 || Math.sign(positions.get(target)[axis] - positions.get(source)[axis]) === direction)
    if (!isKept) throw new UnsupportedSyntax(`no place for ${target} at the given side of ${source}`)
  }
  for (const { members, step: [stepX] } of alignments) {
    const sameAxis = stepX ? 1 : 0
    if (new Set(members.map(member => positions.get(member)[sameAxis])).size > 1) throw new UnsupportedSyntax(`no line for ${members.join(', ')}`)
  }
  return positions
}

const rowsOf = (positions, cells) => {
  const rows = []
  for (const [item, [x, y]] of positions) {
    rows[y] ??= []
    rows[y][x] = cells.get(item)
  }
  return Array.from(rows, row => Array.from(row ?? [], cell => cell ?? null))
}

export const readArchitecture = parseMermaid

export const architectureToD2 = diagram => {
  const { db } = diagram
  const groups = db.getGroups()
  const parents = new Map([...groups, ...db.getNodes()].map(({ id, in: parent }) => [id, parent]))
  /** The element and the groups around it, from the outside to the inside. */
  const pathOf = id => (id === undefined ? [] : [...pathOf(parents.get(id)), id])

  const stepsIn = new Map()
  for (const { lhsId, lhsDir, rhsId, rhsDir } of db.getEdges()) {
    const step = stepOf(lhsDir, rhsDir)
    const [source, target] = [pathOf(lhsId), pathOf(rhsId)]
    const depth = source.findIndex((id, index) => id !== target[index])
    if (!step || depth < 0 || !target[depth]) continue
    const parent = source[depth - 1]
    stepsIn.set(parent, [...(stepsIn.get(parent) ?? []), {
      source: source[depth],
      target: target[depth],
      step,
      isExact: source[depth] === lhsId && target[depth] === rhsId,
    }])
  }
  const alignmentsIn = Map.groupBy(
    db.getLayoutHints().map(({ direction, members }) => {
      if (new Set(members.map(id => parents.get(id))).size > 1) throw new UnsupportedSyntax('align with members of different groups')
      return { members, step: direction === 'row' ? [1, 0] : [0, 1] }
    }),
    ({ members: [first] }) => parents.get(first))

  const cells = new Map()
  const lineEnds = new Map()
  const gridIn = parent => {
    const items = [...parents.keys()].filter(id => parents.get(id) === parent)
    const positions = placeItems(items, stepsIn.get(parent) ?? [], alignmentsIn.get(parent) ?? [])
    return { options: { gap: 50 }, rows: rowsOf(positions, cells) }
  }
  for (const node of db.getNodes()) {
    const shape = SHAPES_OF_ICONS[node.icon]
    const isPicture = ICON_PATHS[node.icon] && !shape
    if (node.type === 'junction') {
      const dot = { attributes: { shape: 'circle', width: 12, height: 12 } }
      lineEnds.set(node.id, dot)
      cells.set(node.id, keepSize(dot))
      continue
    }
    cells.set(node.id, {
      label: architectureLabel(node),
      attributes: {
        ...(shape ? { shape } : {}),
        ...(isPicture ? { icon: iconAddress(node.icon), 'icon.near': 'top-center', 'label.near': 'bottom-center' } : {}),
        width: 'fit',
        height: 'fit',
      },
    })
  }
  // The groups inside a group must be there first.
  for (const group of groups.toSorted((left, right) => pathOf(right.id).length - pathOf(left.id).length)) {
    const icon = ICON_PATHS[group.icon] ? { icon: iconAddress(group.icon), 'icon.near': 'top-left' } : {}
    cells.set(group.id, { label: architectureLabel(group), attributes: icon, grid: gridIn(group.id) })
  }
  const endOf = id => lineEnds.get(id) ?? cells.get(id)
  const edges = db.getEdges().map(({ lhsId, rhsId, lhsInto, rhsInto, lhsGroup, rhsGroup, title }) => ({
    source: endOf(lhsGroup ? parents.get(lhsId) : lhsId),
    target: endOf(rhsGroup ? parents.get(rhsId) : rhsId),
    label: textOf(title),
    startHead: lhsInto ? 'arrow' : undefined,
    endHead: rhsInto ? 'arrow' : undefined,
  }))
  return gridToD2({ title: titleOf(diagram), ...gridIn(undefined), edges })
}
