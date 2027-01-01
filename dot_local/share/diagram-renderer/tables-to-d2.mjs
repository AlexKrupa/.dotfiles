// Class, ER, and requirement diagrams: parsed Mermaid diagrams to D2 source with tables.

import { DIRECTIONS, Graph, toD2 } from './d2-graph.mjs'
import { checkDirections, parseMermaidCalls, restoreEntities } from './mermaid-parser.mjs'
import { UnsupportedSyntax, labelText, literalText, singleLineText, styleProperties, wrap } from './mermaid-source.mjs'

const NOTE = { shape: 'page' }

const quoteAnnotation = text => `«${literalText(text.trim())}»`

/** `names` are the names of the parser for the three ways to set a style. */
const addStyles = (graph, calls, names, keysOf) => {
  const actions = {
    [names.defineClass]: (classNames, styles) => graph.defineClass(classNames, styleProperties(styles.join(','))),
    [names.setClass]: (ids, classNames) => {
      for (const className of [classNames].flat()) graph.addClass(keysOf(ids), className)
    },
    [names.setStyle]: (ids, styles) => graph.addStyle(keysOf(ids), styleProperties(styles.join(','))),
  }
  for (const { name, args } of calls) actions[name]?.(...args)
}

// ---- Code ----

/** `List~List~int~~` is `List<List<int>>`. Returns the same text if the pairs are not complete. */
const withGenerics = text => {
  let depth = 0
  const converted = text.replace(/~/g, (_, index) => {
    const isOpening = /[\p{L}\p{N}_]/u.test(text[index - 1] ?? '') && /[\p{L}_?*(]/u.test(text[index + 1] ?? '')
    depth += isOpening ? 1 : -1
    return depth < 0 ? '~' : isOpening ? '<' : '>'
  })
  return depth === 0 ? converted : text
}

/** Finds the `:` before the type, or the end of the parameters. Brackets, `::`, and `@get:Rule` have their own `:`. */
const splitType = text => {
  let depth = 0
  let parametersEnd = 0
  for (let index = 0; index < text.length; index++) {
    const character = text[index]
    const isArrow = character === '>' && /[-=]/.test(text[index - 1] ?? '')
    if (/[([<]/.test(character)) depth++
    if (/[)\]>]/.test(character) && !isArrow) depth--
    if (character === ')' && depth === 0) parametersEnd ||= index + 1
    const isInName = text[index - 1] === ':' || text[index + 1] === ':' || /@\w+$/.test(text.slice(0, index))
    if (character === ':' && depth === 0 && !isInName) return [text.slice(0, index), text.slice(index + 1)]
  }
  return parametersEnd ? [text.slice(0, parametersEnd), text.slice(parametersEnd)] : [text, '']
}

const MARKERS = { $: 'static', '*': 'abstract' }

const memberRow = source => {
  const [, visibility, rest] = /^([-+#~]?)(.*)$/s.exec(source.trim())
  const [, start, marker, end] = /^(.*\))([$*])(.*)$/.exec(rest) ?? /^(.*)([$*])()$/.exec(rest) ?? [null, rest, '', '']
  const [name, type] = splitType(literalText(withGenerics(`${start}${end}`.trim())))
  return [[visibility, name.trim()].filter(Boolean).join(' '), type.trim(), MARKERS[marker]]
}

// ---- Class diagram ----

const LOLLIPOP = 4
const CLASS_HEADS = { 0: 'hollow-diamond', 1: 'hollow-triangle', 2: 'filled-diamond', 3: 'open-arrow' }

const className = id => id.split('~')[0]

/** The parser keeps only the type parameters of the first mention of a class. */
const classGenerics = calls => {
  const generics = new Map()
  for (const { name, args: [id] } of calls) {
    if (name !== 'addClass' || !id.includes('~')) continue
    const generic = withGenerics(id).slice(className(id).length)
    if ((generics.get(className(id)) ?? generic) !== generic) throw new UnsupportedSyntax(`${className(id)} has different type parameters`)
    generics.set(className(id), generic)
  }
  return generics
}

const isAnnotation = member => /^\s*<<.*>>\s*$/.test(member)

const classGraph = ({ db, calls }) => {
  const graph = new Graph()
  graph.direction = DIRECTIONS[db.getDirection()]
  const generics = classGenerics(calls)
  const members = Map.groupBy(
    calls.filter(({ name, args: [, member] }) => name === 'addMember' && member.trim() && !isAnnotation(member)),
    ({ args: [id] }) => className(id))
  const classKey = id => `class ${id}`
  const namespaceKey = id => id && `namespace ${id}`

  for (const { id, label, parent } of db.getNamespaces().values()) {
    graph.addGroup(namespaceKey(id), labelText(restoreEntities(label)), namespaceKey(parent))
  }
  for (const { id, label, annotations, parent } of db.getClasses().values()) {
    const header = [
      `${singleLineText(restoreEntities(label))}${generics.get(id) ?? ''}`,
      ...annotations.map(text => quoteAnnotation(restoreEntities(text))),
    ]
    graph.addNode(classKey(id), {
      label: header.join(' '),
      rows: (members.get(id) ?? []).map(({ args: [, member] }) => memberRow(member)),
      parent: namespaceKey(parent),
    })
  }
  for (const { id, class: target, text, parent } of db.getNotes().values()) {
    graph.addNode(id, { label: labelText(restoreEntities(text)), attributes: NOTE, parent: namespaceKey(parent) })
    if (target) graph.addEdge({ source: id, target: classKey(className(target)), label: '', isDotted: true })
  }
  const cardinality = text => (text === 'none' ? '' : singleLineText(restoreEntities(text)))
  for (const { id1, id2, title, relation, relationTitle1, relationTitle2 } of db.getRelations()) {
    if ([relation.type1, relation.type2].includes(LOLLIPOP)) throw new UnsupportedSyntax('lollipop interface')
    graph.addEdge({
      source: classKey(id1),
      target: classKey(id2),
      label: labelText(restoreEntities(title ?? '').replace(/^"(.*)"$/, '$1')),
      isDotted: relation.lineType === db.lineType.DOTTED_LINE,
      startHead: CLASS_HEADS[relation.type1],
      endHead: CLASS_HEADS[relation.type2],
      startLabel: cardinality(relationTitle1),
      endLabel: cardinality(relationTitle2),
    })
  }
  const keysOf = ids => ids.split(',').map(id => classKey(className(id.trim())))
  addStyles(graph, calls, { defineClass: 'defineClass', setClass: 'setCssClass', setStyle: 'setCssStyle' }, keysOf)
  return graph
}

// ---- ER diagram ----

const CROW_FEET = {
  ZERO_OR_ONE: 'cf-one',
  ONLY_ONE: 'cf-one-required',
  ZERO_OR_MORE: 'cf-many',
  ONE_OR_MORE: 'cf-many-required',
}

const erGraph = ({ db, calls }) => {
  const graph = new Graph()
  graph.direction = DIRECTIONS[db.getDirection()]
  const subgraphs = db.getSubGraphs()
  const subgraphIds = new Set(subgraphs.map(({ id }) => id))
  const keyOf = name => `${subgraphIds.has(name) ? 'subgraph' : 'entity'} ${name}`
  const parents = new Map(subgraphs.flatMap(({ id, nodes }) => nodes.map(name => [name, keyOf(id)])))

  // The parser adds the inner subgraphs first.
  for (const { id, title } of subgraphs.toReversed()) {
    graph.addGroup(keyOf(id), labelText(restoreEntities(title)), parents.get(id))
  }
  const names = new Map()
  for (const [name, { id, alias, attributes }] of db.getEntities()) {
    names.set(id, name)
    if (subgraphIds.has(name)) {
      if (attributes.length || alias) throw new UnsupportedSyntax(`${name} is an entity and a subgraph`)
      continue
    }
    graph.addNode(keyOf(name), {
      label: singleLineText(restoreEntities(alias || name)),
      rows: attributes.map(({ type, name: attribute, keys, comment }) => [
        literalText(restoreEntities(attribute)),
        literalText(withGenerics(restoreEntities(type))),
        [keys.join(', '), literalText(restoreEntities(comment))].filter(Boolean).join(' - '),
      ]),
      parent: parents.get(name),
    })
  }
  for (const { entityA, entityB, roleA, relSpec } of db.getRelationships()) {
    // The parser gives the cardinality of the second entity first.
    const [startHead, endHead] = [relSpec.cardB, relSpec.cardA].map(cardinality => CROW_FEET[cardinality])
    if (!startHead || !endHead) throw new UnsupportedSyntax('unknown cardinality')
    graph.addEdge({
      source: keyOf(names.get(entityA) ?? entityA),
      target: keyOf(names.get(entityB) ?? entityB),
      label: labelText(restoreEntities(roleA)),
      isDotted: relSpec.relType === 'NON_IDENTIFYING',
      startHead,
      endHead,
    })
  }
  addStyles(graph, calls, { defineClass: 'addClass', setClass: 'setClass', setStyle: 'addCssStyles' }, ids => ids.map(keyOf))
  return graph
}

// ---- Requirement diagram ----

/** A table row has one line, so a long text continues in the next rows. */
const textRows = (name, text) =>
  wrap(singleLineText(restoreEntities(text))).split('\n').map((line, index) => [index === 0 ? name : '', line])

/** The parser ignores a second element with the same name, and the first of two equal fields. */
const checkRepeatedParts = calls => {
  const elements = new Set()
  const fields = new Set()
  for (const { name, args: [value] } of calls) {
    if (name.startsWith('setNew')) {
      if (fields.has(name)) throw new UnsupportedSyntax(`an element has two values for the same field: ${value}`)
      fields.add(name)
    }
    if (!['addRequirement', 'addElement'].includes(name)) continue
    if (elements.has(value)) throw new UnsupportedSyntax(`two elements with the name ${value}`)
    elements.add(value)
    fields.clear()
  }
}

const requirementGraph = ({ db, calls }) => {
  const graph = new Graph()
  graph.direction = DIRECTIONS[db.getDirection()]
  checkRepeatedParts(calls)
  const addTable = (name, type, fields) => graph.addNode(name, {
    label: `${singleLineText(restoreEntities(name))} ${quoteAnnotation(type)}`,
    rows: Object.entries(fields).filter(([, text]) => text).flatMap(([field, text]) => textRows(field, text)),
  })
  for (const { name, type, requirementId, text, risk, verifyMethod } of db.getRequirements().values()) {
    addTable(name, type, { ID: requirementId, Text: text, Risk: risk, Verification: verifyMethod })
  }
  for (const { name, type, docRef } of db.getElements().values()) {
    addTable(name, 'Element', { Type: type, 'Doc Ref': docRef })
  }
  for (const { type, src, dst } of db.getRelationships()) {
    const isContainment = type === 'contains'
    graph.addEdge({
      source: src,
      target: dst,
      label: `«${type}»`,
      isDotted: !isContainment,
      ...(isContainment ? { startHead: 'circle' } : { endHead: 'open-arrow' }),
    })
  }
  addStyles(graph, calls, { defineClass: 'defineClass', setClass: 'setClass', setStyle: 'setCssStyle' }, ids => ids)
  return graph
}

/** The parsed diagram that the functions below draw. */
export const readTables = async source => {
  checkDirections(source)
  return parseMermaidCalls(source)
}

export const classToD2 = (diagram, layout) => toD2(classGraph(diagram), diagram.title, layout)
export const erToD2 = (diagram, layout) => toD2(erGraph(diagram), diagram.title, layout)
export const requirementToD2 = (diagram, layout) => toD2(requirementGraph(diagram), diagram.title, layout)
