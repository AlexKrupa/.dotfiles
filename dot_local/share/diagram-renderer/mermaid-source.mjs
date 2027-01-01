import { colors } from './theme.mjs'

export class UnsupportedSyntax extends Error {}

const WRAP_COLUMNS = 48

/** The colors of changes in Mermaid sources, which are readable in each viewer, and their roles. */
const CHANGE_COLORS = { '#2da44e': 'added', '#cf222e': 'removed', '#d4a72c': 'changed', '#e16f24': 'affected' }

export const withThemeColors = source =>
  source.replace(/^[ \t]*(classDef|style|linkStyle)\b.*$/gm, line =>
    line.replace(/#[0-9a-f]{6}\b/gi, color => colors()[CHANGE_COLORS[color.toLowerCase()]] ?? color))

const ENTITIES = { quot: '"', equals: '=', amp: '&', lt: '<', gt: '>', nbsp: ' ', apos: "'" }
const FORMATTING = /<\/?(b|i|u|em|strong|small|sub|sup|span|div|p|code|pre|img|a|font|hr)(\s[^>]*)?>|\bfa[bsrlk]?:fa-|\$\$|^`[^]*`$/i

export const wrap = (line, columnCount = WRAP_COLUMNS) => {
  const rows = ['']
  for (const word of line.split(' ')) {
    const row = rows.at(-1)
    if (row && row.length + 1 + word.length > columnCount) rows.push(word)
    else rows[rows.length - 1] = row ? `${row} ${word}` : word
  }
  return rows.join('\n')
}

const MARKDOWN = /(\*\*?)(?=\S).*?\S?\1|(?<!\w)(__?)(?=\S).*?\S?\2(?!\w)/

export const checkMarkdown = text => {
  if (MARKDOWN.test(text)) throw new UnsupportedSyntax(`formatted text: ${text}`)
}

/** Text that Mermaid does not format, for example code. */
export const literalText = raw =>
  raw.replace(/[#&]#?(\w+);/g, (entity, name) =>
    /^\d+$/.test(name) ? String.fromCodePoint(Number(name)) : (ENTITIES[name] ?? entity))

const textLines = raw => {
  if (FORMATTING.test(raw)) throw new UnsupportedSyntax(`formatted text: ${raw}`)
  return literalText(raw.replace(/<br\s*\/?>|\\n/gi, '\n')).split('\n').map(line => line.trim())
}

export const labelText = (raw, columnCount) => textLines(raw).map(line => wrap(line, columnCount)).join('\n')

/** For places that cannot have line breaks. */
export const singleLineText = raw => textLines(raw).join(' ')

export const markColor = label => (label.startsWith('+ ') ? colors().added : label.startsWith('- ') ? colors().removed : null)

/** Text for screen readers, which no picture shows. */
export const isInvisibleText = text => /^(accTitle|accDescr)\s*:/.test(text)

const hasOpenQuote = line => (line.match(/"/g)?.length ?? 0) % 2 === 1

/** Splits the source into statements. Comments and `%%{init}%%` are dropped, because the look is decided here. */
export const readSource = source => {
  const lines = source.replace(/\r/g, '').replace(/%%\{[^]*?\}%%/g, directive => directive.replace(/[^\n]/g, '')).split('\n')
  const statements = []
  let title = null
  let start = lines.findIndex(line => line.trim())
  if (lines[start]?.trim() === '---') {
    const end = lines.findIndex((line, index) => index > start && line.trim() === '---')
    const frontmatter = lines.slice(start + 1, end)
    title = frontmatter.map(line => /^title:\s*["']?(.*?)["']?\s*$/.exec(line)?.[1]).find(Boolean) ?? null
    start = end + 1
  }
  for (let index = Math.max(start, 0); index < lines.length; index++) {
    const number = index + 1
    let text = lines[index].trim()
    if (!text || text.startsWith('%%')) continue
    // Only flowcharts have text over several lines. Elsewhere, a quote is a normal character.
    if (hasOpenQuote(text) && /^(graph|flowchart)\b/.test(statements[0]?.text)) {
      const end = lines.findIndex((line, other) => other > index && hasOpenQuote(line))
      while (index < end) text += `<br>${lines[++index].trim()}`
    }
    statements.push({ number, text })
  }
  return { title, statements }
}

/** Runs `parse` on each statement and adds the line to the reason if it fails. */
export const parseStatements = (statements, parse) => {
  for (const { number, text } of statements) {
    try {
      parse(text)
    } catch (error) {
      if (!(error instanceof UnsupportedSyntax)) throw error
      const detail = error.message ? ` (${error.message})` : ''
      throw new UnsupportedSyntax(`cannot translate line ${number}: ${text}${detail}`)
    }
  }
}

export const styleProperties = text => {
  const style = text.replace(/;\s*$/, '')
  if (style.includes(';')) throw new UnsupportedSyntax('several statements in one line')
  return Object.fromEntries(style.split(/,(?![^(]*\))/).flatMap(pair => {
    const colon = pair.indexOf(':')
    return colon > 0 ? [[pair.slice(0, colon).trim(), pair.slice(colon + 1).trim()]] : []
  }))
}
