import { ADDED, REMOVED, UnsupportedSyntax, isInvisibleText, labelText, parseStatements } from './mermaid-source.mjs'
import { quoted, titleLines } from './d2-source.mjs'

const ACTOR = String.raw`[\p{L}\p{N}_.](?:[\p{L}\p{N}_. ]*[\p{L}\p{N}_.])?`
const MESSAGE = new RegExp(String.raw`^(${ACTOR})\s*(<<-->>|<<->>|-->>|->>|-->|->|--x|-x|--\)|-\))\s*([+-])?\s*(${ACTOR})\s*:(.*)$`, 'u')
const HEADS = { x: 'cross', ')': 'arrow' }
const BRANCHES = { alt: 'else', par: 'and', critical: 'option' }

const markColor = label => (label.startsWith('+ ') ? ADDED : label.startsWith('- ') ? REMOVED : null)

export const sequenceToD2 = ({ title, statements }) => {
  const actors = new Map()
  const activations = new Map()
  const items = []
  const frames = []
  let isNumbered = false
  let diagramTitle = title
  let idCount = 0

  const nextId = prefix => `${prefix}${++idCount}`
  const actor = id => {
    if (!actors.has(id)) actors.set(id, { key: `a${actors.size}`, label: labelText(id) })
    return actors.get(id).key
  }
  const activationsOf = id => activations.get(id) ?? activations.set(id, []).get(id)
  const endpoint = id => [actor(id), ...activationsOf(id)].join('.')
  const deactivate = id => {
    if (!activationsOf(id).pop()) throw new UnsupportedSyntax(`${id} is not active`)
  }
  const activate = id => {
    activationsOf(id).push(nextId('s'))
    // The bar starts at the message that comes directly before `activate`.
    const last = items.at(-1)
    if (last?.targetId === id) last.target = endpoint(id)
    else items.push({ line: `${endpoint(id)}: ""` })
  }

  const addMessage = ([, sourceId, arrow, activation, targetId, text]) => {
    actor(sourceId)
    actor(targetId)
    const label = labelText(text.replace(/^\s*(no)?wrap:/, '').trim())
    const source = endpoint(sourceId)
    if (activation === '+') activationsOf(targetId).push(nextId('s'))
    const color = markColor(label)
    const head = arrow.endsWith('>>') ? null : (HEADS[arrow.at(-1)] ?? 'none')
    const attributes = [
      ...(arrow.includes('--') ? ['style.stroke-dash: 4'] : []),
      ...(color ? [`style.stroke: "${color}"`] : []),
      ...(head ? [`target-arrowhead.shape: ${head}`] : []),
    ]
    const connector = arrow.startsWith('<<') ? '<->' : '->'
    items.push({ source, target: endpoint(targetId), targetId, connector, label, attributes })
    if (activation === '-') deactivate(sourceId)
  }

  const addNote = (ids, text) => {
    ids.forEach(actor)
    const noteId = nextId('n')
    items.push({ noteIds: ids, noteId, label: labelText(text) })
  }

  const openFrame = (kind, text) => {
    const isBranched = kind in BRANCHES
    frames.push({ kind, isBranched })
    const label = labelText(isBranched ? kind : `${kind} ${text}`.trim())
    items.push({ line: `${nextId('f')}: ${quoted(label)} { shape: edge-group${isBranched ? ' { branched: true }' : ''}` })
    if (isBranched) items.push({ line: `${nextId('b')}: ${quoted(labelText(text))} {` })
  }
  const closeFrame = () => {
    const frame = frames.pop()
    if (!frame) throw new UnsupportedSyntax('no open frame')
    items.push({ line: frame.isBranched ? '}}' : '}' })
  }
  const nextBranch = (keyword, text) => {
    const { kind } = frames.at(-1) ?? {}
    if (BRANCHES[kind] !== keyword) throw new UnsupportedSyntax(`${keyword} outside its frame`)
    items.push({ line: `}\n${nextId('b')}: ${quoted(labelText(text))} {` })
  }

  const [header, ...body] = statements
  parseStatements([header], text => {
    if (!/^sequenceDiagram;?$/.test(text)) throw new UnsupportedSyntax()
  })
  parseStatements(body, statement => {
    const text = statement.replace(/;$/, '')
    if (text.replace(/[#&]#?\w+;/g, '').includes(';')) throw new UnsupportedSyntax('several statements in one line')
    if (isInvisibleText(text)) return
    if (text === 'end') return closeFrame()
    if (text === 'autonumber') {
      if (items.some(item => item.source)) throw new UnsupportedSyntax('numbers start after the first message')
      return void (isNumbered = true)
    }

    const [, titleText] = /^title\s*:?\s*(.+)$/.exec(text) ?? []
    if (titleText) return void (diagramTitle = titleText)

    const [, kind, id, label] = /^(participant|actor)\s+(.+?)(?:\s+as\s+(.+))?$/.exec(text) ?? []
    if (kind) {
      if (/[@{}]/.test(id)) throw new UnsupportedSyntax()
      actor(id)
      Object.assign(actors.get(id), { label: labelText(label ?? id), isPerson: kind === 'actor' })
      return
    }
    const [, change, changedId] = /^(activate|deactivate)\s+(.+)$/.exec(text) ?? []
    if (change) return change === 'activate' ? activate(changedId) : deactivate(changedId)

    const [, noteIds, noteText] = /^note\s+(?:over|(?:left|right)\s+of)\s+([^:]+?)\s*:\s*(.+)$/i.exec(text) ?? []
    if (noteIds) return addNote(noteIds.split(',').map(noteId => noteId.trim()), noteText)

    const [, frameKind, frameText] = /^(alt|par|critical|opt|loop|break)(?:\s+(.*))?$/.exec(text) ?? []
    if (frameKind) return openFrame(frameKind, frameText ?? '')
    const [, keyword, branchText] = /^(else|and|option)(?:\s+(.*))?$/.exec(text) ?? []
    if (keyword) return nextBranch(keyword, branchText ?? '')

    const message = MESSAGE.exec(text)
    if (!message) throw new UnsupportedSyntax()
    addMessage(message)
  })
  if (frames.length) throw new UnsupportedSyntax(`${frames.at(-1).kind} has no end`)

  const actorKeys = [...actors.values()].map(({ key }) => key)
  const actorLine = ({ key, label, isPerson }) => {
    const color = markColor(label)
    const attributes = [...(isPerson ? ['shape: person'] : []), ...(color ? [`style.stroke: "${color}"`] : [])]
    return `${key}: ${quoted(label)} { ${attributes.join('; ')} }`
  }
  const noteLines = ({ noteIds, noteId, label }) => {
    const positions = noteIds.map(id => actorKeys.indexOf(actors.get(id).key))
    return actorKeys.slice(Math.min(...positions), Math.max(...positions) + 1)
      .map((key, index) => `${key}.${noteId}: ${index === 0 ? quoted(label) : ''} { shape: page }`)
  }
  const itemLines = item => {
    if (item.line) return [item.line]
    if (item.noteId) return noteLines(item)
    const { source, connector, target, label, attributes } = item
    return [`${source} ${connector} ${target}: ${quoted(label)} { ${attributes.join('; ')} }`]
  }
  return [
    `layout: sequence { numbered: ${isNumbered} }`,
    ...titleLines(diagramTitle),
    ...[...actors.values()].map(actorLine),
    ...items.flatMap(itemLines),
  ].join('\n')
}
