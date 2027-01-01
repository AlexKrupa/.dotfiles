// Packet, kanban, timeline, journey, event modeling, and Cynefin diagrams to D2 grids.

import { LANE_COLORS, PLAIN_TEXT, gridToD2, laneColor, textOf, titleOf, transpose } from './d2-grid.mjs'
import { parseMermaid, parseMermaidCalls, restoreEntities } from './mermaid-parser.mjs'
import { ADDED, REMOVED, UnsupportedSyntax, literalText, parseStatements, readSource } from './mermaid-source.mjs'

const YELLOW = '#f1fa8c'
const MUTED = '#6272a4'

const plainText = (label, style = {}) => ({ label, style: { ...PLAIN_TEXT, ...style } })

const times = (count, value) => Array(count).fill(value)

const CARD_COLUMNS = 28

/** Many cells are next to each other, so their text must be narrower than in other diagrams. */
const narrow = (text, columnCount = CARD_COLUMNS) => {
  const wrapLine = line => {
    const rows = ['']
    for (const word of line.split(/\s/)) {
      const row = `${rows.at(-1)} ${word}`.trim()
      if (!rows.at(-1) || row.length <= columnCount) rows[rows.length - 1] = row
      else rows.push(word)
    }
    return rows.join('\n')
  }
  return text.split('\n').map(wrapLine).join('\n')
}

// ---- Packet ----

const BIT_WIDTH = 26
const CHARACTER_WIDTH = 10
const FIELD_PADDING = 12
const MAX_STACKED_LENGTH = 8

const greatestDivisor = (left, right) => (right === 0 ? left : greatestDivisor(right, left % right))

const longestWord = text => Math.max(0, ...text.split(/\s/).map(word => word.length))

/** The text of a field with few bits has one letter in each line, as in an RFC. */
const fieldLabel = (text, width) => {
  const columnCount = Math.floor((width - FIELD_PADDING) / CHARACTER_WIDTH)
  if (longestWord(text) > columnCount) return [...text.replace(/\s/g, '')].join('\n')
  return narrow(text, columnCount)
}

export const readPacket = parseMermaid

export const packetToD2 = diagram => {
  const words = diagram.db.getPacket().map(word => word.map(({ start, end, label }) => ({ start, end, text: textOf(label) })))
  const fields = words.flat()
  const rowBits = diagram.db.getConfig().bitsPerRow
  // One column for each bit is not necessary if all fields have, for example, full bytes.
  const columnBits = fields.reduce((bits, { start, end }) => greatestDivisor(bits, greatestDivisor(start, end + 1)), rowBits)
  const bitWidth = Math.max(BIT_WIDTH, ...fields.map(({ start, end, text }) => {
    const length = longestWord(text)
    return length > MAX_STACKED_LENGTH ? (length * CHARACTER_WIDTH + FIELD_PADDING) / (end - start + 1) : 0
  }))
  const rows = words.flatMap(word => {
    const cells = word.map(({ start, end, text }) => {
      const width = Math.ceil((end - start + 1) * bitWidth)
      return {
        columnCount: (end - start + 1) / columnBits,
        bits: { ...plainText(start === end ? `${start}` : `${start}-${end}`, { 'font-size': 14 }), attributes: { width } },
        field: { label: fieldLabel(text, width), attributes: { width } },
      }
    })
    return ['bits', 'field'].map(name => cells.flatMap(cell => times(cell.columnCount, cell[name])))
  })
  const widths = times(rowBits / columnBits, 1).join(' ')
  rows[0] = [...rows[0], ...times(rowBits / columnBits - rows[0].length, null)]
  return gridToD2({ title: titleOf(diagram), options: { gap: 0, widths }, rows })
}

// ---- Kanban ----

const PRIORITY_COLORS = { 'Very High': REMOVED, High: '#ffb86c', Low: '#8be9fd', 'Very Low': MUTED }

export const readKanban = async source => {
  const diagram = await parseMermaid(source)
  const ids = diagram.db.getSections().map(({ id }) => id)
  const repeated = ids.find((id, index) => ids.indexOf(id) !== index)
  if (repeated) throw new UnsupportedSyntax(`two columns with the id ${repeated}`)
  return diagram
}

export const kanbanToD2 = diagram => {
  const { nodes } = diagram.db.getData()
  const cardCell = ({ label, ticket, assigned, priority }) => {
    const details = [ticket, assigned && `@${assigned}`, priority].filter(Boolean).map(textOf).join(' · ')
    const color = PRIORITY_COLORS[priority]
    return { label: [narrow(textOf(label)), narrow(details)].filter(Boolean).join('\n'), style: color ? { stroke: color } : {} }
  }
  const columns = nodes.filter(({ isGroup }) => isGroup).map(({ id, label }) => {
    const cards = nodes.filter(({ parentId }) => parentId === id).map(cardCell)
    return {
      label: textOf(label),
      // The empty last row takes the space that is left, so all cards stay at the top.
      grid: { options: { gap: 12, heights: [...cards.map(() => 'fit'), 1].join(' ') }, rows: [...cards.map(card => [card]), [null]] },
    }
  })
  return gridToD2({ title: titleOf(diagram), options: { gap: 20, widths: 'equal' }, rows: [columns] })
}

// ---- Timeline and journey ----

/** The lexers read a `#` in the text as the start of a comment, and drop the rest of the line. */
const checkComments = (source, pattern) =>
  parseStatements(readSource(source).statements, text => {
    if (pattern.test(text.replace(/#\w+;/g, ''))) throw new UnsupportedSyntax('Mermaid drops the text after #')
  })

/** Sections with the same name stay separate, so they come from the calls. */
const sectionsOf = (calls, taskOf) => {
  const sections = []
  for (const { name, args } of calls) {
    if (name === 'addSection') sections.push({ name: args[0], tasks: [] })
    if (name === 'addTask') {
      if (!sections.length) sections.push({ name: '', tasks: [] })
      sections.at(-1).tasks.push(taskOf(...args))
    }
    if (name === 'addEvent') sections.at(-1).tasks.at(-1).events.push(args[0])
  }
  return sections
}

const sectionRow = sections => sections.flatMap(({ name, tasks }, index) => {
  const cell = { label: textOf(name), style: { stroke: laneColor(index), fill: '#44475a' } }
  return times(Math.max(1, tasks.length), name ? cell : null)
})

/** One list for each column. A section without tasks has an empty column. */
const taskColumns = (sections, columnOf) =>
  sections.flatMap(({ tasks }, index) => (tasks.length ? tasks.map(task => columnOf(task, laneColor(index))) : [[]]))

const withoutEmptyRows = rows => rows.filter(row => row.some(Boolean))

export const readTimeline = source => {
  checkComments(source, /^(?!title\s|section\s)[^#:]+#/)
  return parseMermaidCalls(source)
}

export const timelineToD2 = (diagram, { isTurned = false }) => {
  // The parser gives a text with the colon in front of it.
  const eventText = text => text.replace(/^:\s/, '')
  const sections = sectionsOf(diagram.calls, (period, _, event) => ({ period, events: event ? [event] : [] }))
  const columns = taskColumns(sections, ({ period, events }, color) => [
    { label: narrow(textOf(period)), style: { stroke: color, 'stroke-width': 3 } },
    ...events.map(event => ({ label: narrow(textOf(eventText(event))), style: { bold: false } })),
  ])
  const rows = withoutEmptyRows([sectionRow(sections), ...transpose(columns)])
  const isVertical = (diagram.db.getDirection() === 'TD') !== isTurned
  return gridToD2({ title: titleOf(diagram), options: { gap: 12 }, rows: isVertical ? transpose(rows) : rows })
}

export const readJourney = source => {
  checkComments(source, /^[^#].*#/)
  return parseMermaidCalls(source)
}

const scoreColor = score => (score > 3 ? ADDED : score < 3 ? REMOVED : YELLOW)

const journeyTask = (name, data) => {
  const [score, people = '', ...rest] = data.slice(1).split(':')
  if (!score.trim() || Number.isNaN(Number(score))) throw new UnsupportedSyntax(`the score of ${name} is not a number`)
  if (rest.length) throw new UnsupportedSyntax(`${name} has text after the people`)
  return { name, score: Number(score), people: people.split(',').map(person => person.trim()).filter(Boolean) }
}

export const journeyToD2 = (diagram, { isTurned = false }) => {
  const sections = sectionsOf(diagram.calls, journeyTask)
  const columns = taskColumns(sections, ({ name, score, people }, color) => [
    { label: narrow(textOf(name)), style: { stroke: color } },
    { label: `${score}`, style: { fill: scoreColor(score), stroke: scoreColor(score), 'font-color': '#282a36' } },
    people.length ? plainText(people.map(textOf).join('\n')) : null,
  ])
  const [tasks = [], scores = [], people = []] = transpose(columns)
  const rows = withoutEmptyRows([
    [null, ...sectionRow(sections)],
    [null, ...tasks],
    [plainText('Score'), ...scores],
    people.some(Boolean) ? [plainText('People'), ...people] : [],
  ])
  return gridToD2({ title: titleOf(diagram), options: { gap: 12 }, rows: isTurned ? transpose(rows) : rows })
}

// ---- Cynefin ----

const CYNEFIN_DOMAINS = {
  complex: ['Probe → Sense → Respond', 'Emergent Practices'],
  complicated: ['Sense → Analyse → Respond', 'Good Practices'],
  confusion: ['Disorder'],
  chaotic: ['Act → Sense → Respond', 'Novel Practices'],
  clear: ['Sense → Categorise → Respond', 'Best Practices'],
}

export const readCynefin = parseMermaid

export const cynefinToD2 = diagram => {
  const domains = diagram.db.getDomains()
  const cells = Object.fromEntries(Object.entries(CYNEFIN_DOMAINS).map(([name, description], index) => {
    const items = (domains.get(name)?.items ?? []).map(({ label }) => ({ label: textOf(label) }))
    return [name, {
      label: name[0].toUpperCase() + name.slice(1),
      style: { stroke: LANE_COLORS[index] },
      grid: {
        options: { gap: 10, heights: ['fit', ...items.map(() => 'fit'), 1].join(' ') },
        rows: [[plainText(description.join('\n'), { 'font-size': 14 })], ...items.map(item => [item]), [null]],
      },
    }]
  }))
  const edges = diagram.db.getTransitions().map(({ from, to, label }) =>
    ({ source: cells[from], target: cells[to], label: textOf(label), endHead: 'arrow' }))
  const { complex, complicated, confusion, chaotic, clear } = cells
  return gridToD2({
    title: titleOf(diagram),
    options: { gap: 50, widths: 'equal' },
    rows: [[complex, complicated], [confusion, confusion], [chaotic, clear]],
    edges,
  })
}

// ---- Event modeling ----

const INTERFACES = { lane: 'UI/Automation', order: 0 }
const MESSAGES = { lane: 'Command/Read Model', order: 1 }
const EVENTS = { lane: 'Events', order: 2 }
const ENTITY_KINDS = {
  ui: { ...INTERFACES, color: '#f8f8f2' },
  pcr: { ...INTERFACES, color: '#ff79c6' },
  processor: { ...INTERFACES, color: '#ff79c6' },
  cmd: { ...MESSAGES, color: '#8be9fd' },
  command: { ...MESSAGES, color: '#8be9fd' },
  rmo: { ...MESSAGES, color: ADDED },
  readmodel: { ...MESSAGES, color: ADDED },
  evt: { ...EVENTS, color: '#ffb86c' },
  event: { ...EVENTS, color: '#ffb86c' },
}

/** `getState` of the parsed diagram measures text in a browser, so the frames come from the parser. */
export const readEventModel = async source => {
  const { calls, ...diagram } = await parseMermaidCalls(source)
  return { ...diagram, model: calls.find(({ name }) => name === 'setAst').args[0] }
}

/** Removes the braces or the quotes, and the indent that all lines have. */
const dataText = raw => {
  const lines = literalText(restoreEntities(raw)).trim().slice(1, -1).split('\n').filter(line => line.trim())
  const indent = Math.min(...lines.map(line => /^\s*/.exec(line)[0].length))
  return lines.map(line => line.slice(indent).trimEnd()).join('\n')
}

/** An entity with two parts has a namespace, and each namespace has its own lane. */
const entityParts = id => {
  const parts = id.split('.')
  return parts.length === 2 ? { namespace: parts[0], name: parts[1] } : { namespace: '', name: id }
}

export const eventModelToD2 = (diagram, { isTurned = false }) => {
  const { frames, dataEntities, noteEntities, gwtEntities } = diagram.model
  const dataOf = ({ dataInlineValue, dataReference }) => {
    if (dataInlineValue) return dataText(dataInlineValue)
    if (!dataReference) return ''
    const entity = dataEntities.find(({ name }) => name === dataReference.$refText)
    if (!entity) throw new UnsupportedSyntax(`no data with the name ${dataReference.$refText}`)
    return dataText(entity.dataBlockValue)
  }
  const boxes = frames.map(frame => {
    const { lane, order, color } = ENTITY_KINDS[frame.modelEntityType]
    const { namespace, name } = entityParts(frame.entityIdentifier)
    const code = dataOf(frame)
    const cell = { label: textOf(name), style: { stroke: color } }
    if (code) cell.grid = { options: { gap: 10 }, rows: [[{ code }]] }
    return { frame, cell, order, lane: namespace ? `${lane}\n${namespace}` : lane }
  })
  const boxOf = ({ $refText }) => {
    const box = boxes.find(({ frame }) => frame.name === $refText)
    if (!box) throw new UnsupportedSyntax(`no frame with the number ${$refText}`)
    return box
  }

  const edges = boxes.flatMap((box, index) => {
    const isReset = box.frame.$type === 'EmResetFrame'
    const previous = isReset ? undefined : boxes.slice(0, index).findLast(({ lane }) => lane !== box.lane)
    const sources = box.frame.sourceFrames.length ? box.frame.sourceFrames.map(boxOf) : [previous].filter(Boolean)
    return sources.map(source => ({ source: source.cell, target: box.cell, label: '', endHead: 'arrow' }))
  })

  const statementText = statements => statements.map(({ entityIdentifier }) => entityIdentifier.$refText).join(', ')
  const notes = [
    ...noteEntities.map(({ sourceFrame, dataBlockValue }) => ({ box: boxOf(sourceFrame), text: dataText(dataBlockValue) })),
    ...gwtEntities.map(({ sourceFrame, givenStatements, whenStatements, thenStatements }) => ({
      box: boxOf(sourceFrame),
      text: [['given', givenStatements], ['when', whenStatements], ['then', thenStatements]]
        .filter(([, statements]) => statements.length)
        .map(([word, statements]) => `${word} ${statementText(statements)}`).join('\n'),
    })),
  ]
  const noteColumns = boxes.map(box =>
    notes.filter(note => note.box === box).map(({ text }) => ({ label: text, attributes: { shape: 'page' }, style: { bold: false } })))

  const lanes = [...Map.groupBy(boxes, ({ lane }) => lane)].sort(([, [left]], [, [right]]) => left.order - right.order)
  const rows = [
    ...lanes.map(([lane, members]) => [plainText(lane), ...boxes.map(box => (members.includes(box) ? box.cell : null))]),
    ...transpose(noteColumns).map((row, index) => [index === 0 ? plainText('Notes') : null, ...row]),
  ]
  return gridToD2({ title: titleOf(diagram), options: { gap: 36 }, rows: isTurned ? transpose(rows) : rows, edges })
}
