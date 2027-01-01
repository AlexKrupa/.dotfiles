// C4 diagrams: parsed Mermaid diagrams to D2 source with boxes, people, and frames.

import { Graph, toD2 } from './d2-graph.mjs'
import { restoreEntities } from './mermaid-parser.mjs'
import { UnsupportedSyntax, labelText, markColor, singleLineText, wrap } from './mermaid-source.mjs'
import { colors } from './theme.mjs'

const TEXT_COLUMNS = 30
const SHAPES = {
  person: { shape: 'c4-person' },
  db: { shape: 'cylinder' },
  queue: { shape: 'queue' },
  box: { 'style.border-radius': 8 },
}
/** Words in `$shape`, `$sprite`, and `$tags` that select a shape in Mermaid. */
const SHAPE_WORDS = {
  person: 'person', box: 'box', rounded: 'box', component: 'box',
  cylinder: 'db', database: 'db', db: 'db', queue: 'queue', pipe: 'queue',
}
// The parser gives these types in capitals if the source has none.
const BOUNDARY_TYPES = { ENTERPRISE: 'Enterprise', SYSTEM: 'System', CONTAINER: 'Container', system: 'System', node: 'Node' }
const externalStyle = () => ({ 'style.stroke': colors().mutedLine, 'style.fill': colors().strongBox })
const ADD_ELEMENT = /^add(PersonOrSystem|Container|Component|PersonOrSystemBoundary|ContainerBoundary|DeploymentNode)$/

/** A field is an object or, after an update of the style, a string. */
const textOf = field => restoreEntities(field?.text ?? field ?? '')

const capitalized = word => word[0].toUpperCase() + word.slice(1)

const styleOf = ({ bgColor, fontColor, borderColor }) => ({ fill: bgColor, color: fontColor, stroke: borderColor })

const shapeOf = ({ shape, sprite, tags = '' }, type) => {
  const word = [shape, sprite, ...tags.split(',')].find(name => SHAPE_WORDS[name?.trim().toLowerCase()])
  return word ? SHAPE_WORDS[word.trim().toLowerCase()] : type === 'person' ? 'person' : (/_(db|queue)$/.exec(type)?.[1] ?? 'box')
}

/** An argument is a value or, for a named argument, an object with one field. */
const namedArguments = (names, values) =>
  Object.assign({}, ...names.map((name, index) => {
    const value = values[index]
    return value && typeof value === 'object' ? value : { [name]: value }
  }))

/** Mermaid keeps only the last element with an alias. */
const checkAliases = calls => {
  const aliases = new Set()
  for (const { name, args } of calls) {
    if (!ADD_ELEMENT.test(name)) continue
    const alias = name === 'addPersonOrSystemBoundary' || name === 'addContainerBoundary' ? args[0] : args[1]
    if (aliases.has(alias)) throw new UnsupportedSyntax(`two elements with the alias ${alias}`)
    aliases.add(alias)
  }
}

/** Mermaid keeps only the last line between two elements, so the lines come from the calls. */
const addLines = (graph, calls, isNumbered) => {
  const styles = new Map()
  for (const { name, args: [, source, target, ...values] } of calls) {
    if (name !== 'updateRelStyle') continue
    const { textColor, lineColor } = namedArguments(['textColor', 'lineColor'], values)
    styles.set(`${source}\0${target}`, { color: textColor, stroke: lineColor })
  }
  const lines = calls.filter(({ name }) => name === 'addRel')
  for (const [index, { args: [type, source, target, label, ...values] }] of lines.entries()) {
    const { techn, descr } = namedArguments(['techn', 'descr'], values)
    const text = labelText(textOf(label), TEXT_COLUMNS)
    const details = [techn && `[${labelText(textOf(techn), TEXT_COLUMNS)}]`, descr && labelText(textOf(descr), TEXT_COLUMNS)]
    const mark = markColor(text)
    const style = styles.get(`${source}\0${target}`)
    const line = {
      label: [isNumbered ? `${index + 1}: ${text}` : text, ...details].filter(Boolean).join('\n'),
      style: { ...style, stroke: style?.stroke ?? mark },
    }
    const heads = { startHead: ['birel', 'rel_b'].includes(type) && 'arrow', endHead: type !== 'rel_b' && 'arrow' }
    // The layout puts the source above the target.
    if (type === 'rel_u') graph.addEdge({ ...line, source: target, target: source, startHead: 'arrow' })
    else graph.addEdge({ ...line, ...heads, source, target })
  }
}

const c4Graph = ({ db, calls }) => {
  const graph = new Graph()
  checkAliases(calls)
  const parentOf = ({ parentBoundary }) => (parentBoundary === 'global' ? undefined : parentBoundary)

  for (const boundary of db.getBoundaries()) {
    if (boundary.alias === 'global') continue
    const type = singleLineText(textOf(boundary.type))
    const description = singleLineText(textOf(boundary.descr))
    const name = [singleLineText(textOf(boundary.label)), type && `[${BOUNDARY_TYPES[type] ?? type}]`].filter(Boolean).join(' ')
    graph.addGroup(boundary.alias, description ? `${name} - ${description}` : name, parentOf(boundary))
    graph.addStyle([boundary.alias], styleOf(boundary))
  }
  for (const element of db.getC4ShapeArray()) {
    const fullType = textOf(element.typeC4Shape)
    const isExternal = fullType.startsWith('external_')
    const type = fullType.replace('external_', '')
    const name = `${isExternal ? 'External ' : ''}${capitalized(type.replace(/_(db|queue)$/, ''))}`
    const technology = singleLineText(textOf(element.techn))
    const description = labelText(textOf(element.descr), TEXT_COLUMNS)
    graph.addNode(element.alias, {
      label: [
        labelText(textOf(element.label), TEXT_COLUMNS),
        wrap(`[${technology ? `${name}: ${technology}` : name}]`, TEXT_COLUMNS),
        ...(description ? ['', description] : []),
      ].join('\n'),
      attributes: { ...SHAPES[shapeOf(element, type)], ...(isExternal ? externalStyle() : {}) },
      parent: parentOf(element),
    })
    graph.addStyle([element.alias], styleOf(element))
  }
  addLines(graph, calls, db.getC4Type() === 'C4Dynamic')
  return graph
}

export const c4ToD2 = (diagram, layout) =>
  toD2(c4Graph(diagram), singleLineText(restoreEntities(diagram.db.getTitle())) || diagram.title, layout)
