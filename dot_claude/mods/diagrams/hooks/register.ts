import type { EngineInterface, Register } from 'claude-code'

// The other Mermaid types are charts, which prismantis draws well as text.
const DIAGRAM = /^(graph|flowchart|sequenceDiagram|stateDiagram|classDiagram|erDiagram)\b/
const FENCE = /^ {0,3}(`{3,}|~{3,})\s*(.*?)\s*$/
const PREAMBLE = /^\s*(---\n[\s\S]*?\n---\n|%%.*\n|\n)/
// Claude Code limits the pictures of one message to 2 MiB together.
const MAX_REPLY_BYTES = 2 * 1024 * 1024
const RENDER_TIMEOUT_MS = 25_000

type Picture = { path: string; sizeBytes: number } | { reason: string }
type Block = { firstLine: number; lastLine: number; source: string }

const pictures = new Map<string, Promise<Picture>>()

const isDiagram = (source: string): boolean => {
  let rest = source
  while (PREAMBLE.test(rest)) rest = rest.replace(PREAMBLE, '')
  return DIAGRAM.test(rest.trimStart())
}

const findDiagrams = (lines: string[]): Block[] => {
  const blocks: Block[] = []
  let open: { marker: string; language: string; line: number } | undefined
  lines.forEach((line, index) => {
    const [, marker, info = ''] = FENCE.exec(line) ?? []
    if (!marker) return
    if (!open) {
      open = { marker, language: info.split(/\s/)[0]!.toLowerCase(), line: index }
      return
    }
    if (info || !marker.startsWith(open.marker)) return
    const source = lines.slice(open.line + 1, index).join('\n')
    if (open.language === 'mermaid' && isDiagram(source)) blocks.push({ firstLine: open.line, lastLine: index, source })
    open = undefined
  })
  return blocks
}

const draw = async ($: EngineInterface, source: string): Promise<Picture> => {
  try {
    const renderer = `${await $.env.get('HOME')}/.local/bin/diagram-renderer`
    const { exitCode, stdout, stderr } = await $.process.run([renderer], { stdin: source, timeoutMs: RENDER_TIMEOUT_MS })
    if (exitCode !== 0) return { reason: stderr.trim().replace(/^diagram-renderer: /, '') }
    const path = stdout.trim()
    return { path, sizeBytes: (await $.fs.stat(path)).size }
  } catch (error) {
    return { reason: error instanceof Error ? error.message : String(error) }
  }
}

// A redraw asks for the same picture again.
const pictureOf = ($: EngineInterface, source: string): Promise<Picture> => {
  const known = pictures.get(source)
  if (known) return known
  const picture = draw($, source)
  pictures.set(source, picture)
  return picture
}

export const register: Register = on => {
  on('ui.render', { component: 'AssistantMessage', surface: 'terminal' }, async ($, e, next) => {
    const lines = e.props.text.split('\n')
    const blocks = findDiagrams(lines)
    if (blocks.length === 0) return next(e)

    const drawn = await Promise.all(blocks.map(block => pictureOf($, block.source)))
    let replyBytes = 0
    const output: string[] = []
    let nextLine = 0
    blocks.forEach(({ firstLine, lastLine }, index) => {
      const picture = drawn[index]!
      output.push(...lines.slice(nextLine, firstLine))
      nextLine = lastLine + 1
      if ('path' in picture && replyBytes + picture.sizeBytes <= MAX_REPLY_BYTES) {
        replyBytes += picture.sizeBytes
        output.push('', `![Diagram](${picture.path})`, '')
        return
      }
      const reason = 'path' in picture ? 'the pictures of this reply are larger than 2 MB' : picture.reason
      output.push(...lines.slice(firstLine, nextLine), '', `\`${reason.replace(/`/g, "'")}\``, '')
    })
    output.push(...lines.slice(nextLine))
    return next({ ...e, props: { ...e.props, text: output.join('\n') } })
  })
}
