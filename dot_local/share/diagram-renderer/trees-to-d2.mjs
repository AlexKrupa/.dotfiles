// Mind maps, Ishikawa diagrams, and tree views: parsed Mermaid diagrams to D2 source.

import { Graph, toD2 } from './d2-graph.mjs'
import { restoreEntities } from './mermaid-parser.mjs'
import { UnsupportedSyntax, labelText, literalText, markColor } from './mermaid-source.mjs'

const ROUNDED = { 'style.border-radius': 8 }

/** Adds the children of a node, with lines that `connect` makes from the parent and the child. */
const addBranches = (graph, children, parentId, { contentOf, connect }) => {
  for (const child of children) {
    const id = `${graph.nodes.size}`
    const content = contentOf(child)
    const stroke = markColor(content.label)
    graph.addNode(id, content)
    graph.addStyle([id], { stroke })
    graph.addEdge({ label: '', style: { stroke }, ...connect(parentId, id) })
    addBranches(graph, child.children, id, { contentOf, connect })
  }
}

// ---- Mind map ----

const MARKDOWN = /(\*\*?)(?=\S).*?\S?\1|(?<!\w)(__?)(?=\S).*?\S?\2(?!\w)/

const mindmapLabel = ({ descr }) => {
  const text = restoreEntities(descr)
  if (MARKDOWN.test(text)) throw new UnsupportedSyntax(`formatted text: ${text}`)
  return labelText(text)
}

const leafCount = ({ children }) => children.reduce((count, child) => count + leafCount(child), 0) || 1

/** The first branches with about half of the leaves are on the right side. */
const splitBranches = branches => {
  const total = branches.reduce((count, branch) => count + leafCount(branch), 0)
  let count = 0
  const right = branches.filter((branch, index) => {
    const isRight = index === 0 || count + leafCount(branch) / 2 <= total / 2
    count += leafCount(branch)
    return isRight
  })
  return [right, branches.slice(right.length)]
}

const mindmapGraph = ({ db }) => {
  const { nodeType } = db
  const shapes = {
    [nodeType.DEFAULT]: ROUNDED,
    [nodeType.ROUNDED_RECT]: { 'style.border-radius': 99 },
    [nodeType.RECT]: {},
    [nodeType.CIRCLE]: { shape: 'circle' },
    [nodeType.CLOUD]: { shape: 'cloud' },
    [nodeType.BANG]: { 'style.double-border': true },
    [nodeType.HEXAGON]: { shape: 'hexagon' },
  }
  const graph = new Graph()
  graph.direction = 'right'
  const root = db.getMindmap()
  if (!root) throw new UnsupportedSyntax('the mind map is empty')
  const contentOf = node => ({ label: mindmapLabel(node), attributes: shapes[node.type] })
  graph.addNode('root', contentOf(root))
  const [right, left] = splitBranches(root.children)
  addBranches(graph, right, 'root', { contentOf, connect: (parent, child) => ({ source: parent, target: child }) })
  addBranches(graph, left, 'root', { contentOf, connect: (parent, child) => ({ source: child, target: parent }) })
  return graph
}

// ---- Ishikawa diagram ----

const ishikawaGraph = ({ db }) => {
  const graph = new Graph()
  graph.direction = 'right'
  const root = db.getRoot()
  if (!root) throw new UnsupportedSyntax('the diagram is empty')
  const contentOf = ({ text }) => ({ label: labelText(restoreEntities(text)), attributes: ROUNDED })
  graph.addNode('root', { ...contentOf(root), attributes: { ...ROUNDED, 'style.stroke-width': 4 } })
  addBranches(graph, root.children, 'root', {
    contentOf,
    connect: (parent, child) => ({ source: child, target: parent, endHead: 'arrow' }),
  })
  return graph
}

// ---- Tree view ----

const INVISIBLE = { 'style.fill': 'transparent', 'style.stroke': 'transparent' }
const CELL = { ...INVISIBLE, height: 20, 'style.font-size': 16, 'style.bold': false, 'label.near': 'center-left' }
const NAME = { ...CELL, 'style.font': 'mono' }
const DESCRIPTION = { ...CELL, 'style.italic': true, 'style.font-color': '#a4aed0' }
const HIGHLIGHT = '#f1fa8c'

const treeRows = (nodes, indent, isTop) =>
  nodes.flatMap((node, index) => {
    const isLast = index === nodes.length - 1
    const [branch, nextIndent] = isTop ? ['', ''] : isLast ? ['└── ', '    '] : ['├── ', '│   ']
    return [{ node, guide: indent + branch }, ...treeRows(node.children, indent + nextIndent, false)]
  })

const treeViewGraph = ({ db }) => {
  const graph = new Graph()
  const rows = treeRows(db.getRoot().children, '', true)
  if (!rows.length) throw new UnsupportedSyntax('the tree is empty')
  const hasDescriptions = rows.some(({ node }) => node.description)
  graph.attributes = { 'grid-rows': rows.length, 'grid-columns': hasDescriptions ? 2 : 1, 'grid-gap': 0 }
  for (const [index, { node, guide }] of rows.entries()) {
    const name = literalText(restoreEntities(node.name))
    const isHighlighted = node.cssClass?.split(/\s+/).includes('highlight')
    const color = markColor(name) ?? (isHighlighted ? HIGHLIGHT : null)
    graph.addNode(`name ${index}`, {
      label: `${guide}${name}${node.nodeType === 'directory' ? '/' : ''}`,
      attributes: { ...NAME, ...(color ? { 'style.font-color': color } : {}) },
    })
    if (hasDescriptions) {
      graph.addNode(`description ${index}`, {
        label: literalText(restoreEntities(node.description ?? '')),
        attributes: DESCRIPTION,
      })
    }
  }
  return graph
}

export const mindmapToD2 = (diagram, layout) => toD2(mindmapGraph(diagram), diagram.title, { ...layout, isTurned: false })
export const ishikawaToD2 = (diagram, layout) => toD2(ishikawaGraph(diagram), diagram.title, layout)
export const treeViewToD2 = (diagram, layout) =>
  toD2(treeViewGraph(diagram), diagram.title ?? diagram.db.getDiagramTitle(), { ...layout, isTurned: false })
