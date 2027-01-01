// Railroad diagrams: parsed Mermaid grammars to D2 source with one frame for each rule.

import { Graph, toD2 } from './d2-graph.mjs'
import { restoreEntities } from './mermaid-parser.mjs'
import { UnsupportedSyntax, literalText } from './mermaid-source.mjs'

const PURPLE = '#bd93f9'
const DOT = { shape: 'circle', 'style.fill': PURPLE, 'style.stroke': PURPLE }
const END = { ...DOT, width: 20, height: 20 }
const POINT = { ...DOT, width: 8, height: 8 }
const COUNT = { shape: 'text', 'style.font-size': 14 }
const BOXES = {
  terminal: { 'style.border-radius': 99, 'style.fill': '#21222c' },
  nonterminal: {},
  special: { 'style.stroke-dash': 4 },
}

/** Spaces at the start or the end are a part of a terminal, so quotes show them. */
const boxText = raw => {
  const text = literalText(restoreEntities(raw))
  return text === text.trim() && text ? text : `"${text}"`
}

const repetitionText = (min, max) => {
  if (max === Infinity) return min > 1 ? `${min} or more times` : ''
  return min === max ? `${min} times` : min > 0 ? `${min} to ${max} times` : `at most ${max} times`
}

class RuleTrack {
  nodeCount = 0
  points = new Set()

  constructor(graph, frame, isOrdered) {
    this.graph = graph
    this.frame = frame
    this.isOrdered = isOrdered
  }

  add(label, attributes) {
    const id = `${this.frame} ${this.nodeCount++}`
    this.graph.addNode(id, { label, attributes, parent: this.frame })
    return id
  }

  addPoint(attributes = POINT) {
    const id = this.add('', attributes)
    this.points.add(id)
    return id
  }

  connect(source, target) {
    const hasArrow = !this.points.has(target) || target === this.end
    this.graph.addEdge({ source, target, label: '', endHead: hasArrow ? 'arrow' : undefined })
  }

  /** A line can start at a box, but a fork needs a point. */
  forkAt(source) {
    if (this.points.has(source)) return source
    const fork = this.addPoint()
    this.connect(source, fork)
    return fork
  }

  /** Draws an expression after `source` and returns the last node. */
  draw(expression, source) {
    switch (expression.type) {
      case 'terminal': return this.drawBox(expression.type, expression.value, source)
      case 'nonterminal': return this.drawBox(expression.type, expression.name, source)
      case 'special': return this.drawBox(expression.type, expression.text, source)
      case 'sequence': return expression.elements.reduce((last, element) => this.draw(element, last), source)
      case 'choice': return this.drawChoice(expression.alternatives, source)
      case 'optional': return this.drawChoice([null, expression.element], source)
      case 'repetition': return this.drawRepetition(expression, source)
      default: throw new UnsupportedSyntax(`unknown expression ${expression.type}`)
    }
  }

  drawBox(type, text, source) {
    const box = this.add(boxText(text), BOXES[type])
    this.connect(source, box)
    return box
  }

  /** ELK does not keep the order of the alternatives. */
  addOrder(number, source) {
    const order = this.add(`${number}`, COUNT)
    this.graph.addEdge({ source, target: order, label: '' })
    return order
  }

  /** An empty alternative is a line around the other ones. */
  drawChoice(alternatives, source) {
    const fork = this.forkAt(source)
    const startOf = index => (this.isOrdered && !alternatives.includes(null) ? this.addOrder(index + 1, fork) : fork)
    const ends = alternatives.map((alternative, index) => (alternative ? this.draw(alternative, startOf(index)) : fork))
    const join = this.addPoint()
    for (const end of ends) this.connect(end, join)
    return join
  }

  drawRepetition({ element, min, max, separator }, source) {
    if (separator) throw new UnsupportedSyntax('a repetition with a separator')
    const fork = min === 0 ? this.forkAt(source) : source
    const start = this.addPoint()
    this.connect(fork, start)
    const last = this.draw(element, start)
    const end = this.addPoint()
    this.connect(last, end)
    // With the start as the source, ELK does not turn the track around.
    const back = { source: start, label: '', startHead: 'arrow' }
    const text = repetitionText(min, max)
    if (text) {
      // ELK puts the label of a line over the boxes next to it, but not a node.
      const count = this.add(text, COUNT)
      this.graph.addEdge({ ...back, target: count })
      this.graph.addEdge({ source: count, target: end, label: '' })
    } else {
      this.graph.addEdge({ ...back, target: end })
    }
    if (min === 0) this.connect(fork, end)
    return end
  }

  drawRule(definition) {
    const last = this.draw(definition, this.addPoint(END))
    this.end = this.addPoint(END)
    this.connect(last, this.end)
  }
}

const railroadGraph = ({ db }, isOrdered) => {
  const rules = db.getRules()
  if (!rules.length) throw new UnsupportedSyntax('the grammar has no rules')
  const graph = new Graph()
  graph.direction = 'right'
  graph.attributes = { 'grid-columns': 1, 'grid-gap': 16 }
  for (const [index, { name, definition }] of rules.entries()) {
    const frame = `rule ${index}`
    graph.addGroup(frame, literalText(restoreEntities(name)), undefined, { direction: 'right', 'label.near': 'top-left' })
    new RuleTrack(graph, frame, isOrdered).drawRule(definition)
  }
  return graph
}

// The tracks of a grammar always go from left to right.
const translate = isOrdered => (diagram, layout) =>
  toD2(railroadGraph(diagram, isOrdered), diagram.title ?? literalText(restoreEntities(diagram.db.getTitle())), { ...layout, isTurned: false })

export const railroadToD2 = translate(false)
/** A PEG parser takes the first alternative that matches, so their order has a meaning. */
export const railroadPegToD2 = translate(true)
