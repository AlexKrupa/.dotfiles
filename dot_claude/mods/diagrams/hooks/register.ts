import type { EngineInterface, Register, RenderChildren } from 'claude-code'

const FENCE = /^ {0,3}(`{3,}|~{3,})\s*(.*?)\s*$/
// Claude Code limits the pictures of one message to 2 MiB together.
const MAX_REPLY_BYTES = 2 * 1024 * 1024
// Prismantis draws a picture with at most this many rows (`imageSize: large`).
const PICTURE_ROWS = 60
const RENDER_TIMEOUT_MS = 25_000
const RETRY_AFTER_MS = 60_000

type Picture = { path: string; sizeBytes: number } | { reason: string; isUnfinished?: boolean }
type Block = { firstLine: number; lastLine: number; source: string }

const pictures = new Map<string, { picture: Promise<Picture>; retryAtMs: number }>()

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
    if (open.language === 'mermaid') {
      blocks.push({ firstLine: open.line, lastLine: index, source: lines.slice(open.line + 1, index).join('\n') })
    }
    open = undefined
  })
  return blocks
}

const draw = async ($: EngineInterface, source: string, options: string[]): Promise<Picture> => {
  try {
    const renderer = `${await $.env.get('HOME')}/.local/bin/diagram-renderer`
    const { exitCode, stdout, stderr } = await $.process.run([renderer, ...options], { stdin: source, timeoutMs: RENDER_TIMEOUT_MS })
    if (exitCode !== 0) return { reason: stderr.trim().replace(/^diagram-renderer: /, '') }
    const path = stdout.trim()
    return { path, sizeBytes: (await $.fs.stat(path)).size }
  } catch (error) {
    return { reason: error instanceof Error ? error.message : String(error), isUnfinished: true }
  }
}

const readTheme = async ($: EngineInterface): Promise<string> => {
  const state = (await $.env.get('XDG_STATE_HOME')) || `${await $.env.get('HOME')}/.local/state`
  // The renderer reports a missing file.
  return $.fs.read(`${state}/theme/active.json`).catch(() => '')
}

// A redraw asks for the same picture again.
const sharedPicture = async ($: EngineInterface, source: string, pane: string[]): Promise<Picture> => {
  const theme = await readTheme($)
  const key = [theme, ...pane, source].join(' ')
  const known = pictures.get(key)
  if (known && Date.now() < known.retryAtMs) return known.picture
  // The theme can change before the renderer starts.
  const options = theme ? [...pane, '--theme', theme] : pane
  const entry = { picture: draw($, source, options), retryAtMs: Infinity }
  pictures.set(key, entry)
  void entry.picture.then(picture => {
    if ('reason' in picture) entry.retryAtMs = picture.isUnfinished ? 0 : Date.now() + RETRY_AFTER_MS
  })
  return entry.picture
}

// Claude Code cancels the calls of a redraw that it no longer needs, but a later redraw can wait for
// the same picture.
const pictureOf = async ($: EngineInterface, source: string, pane: string[]): Promise<Picture> => {
  const picture = await sharedPicture($, source, pane)
  return 'reason' in picture && picture.isUnfinished ? sharedPicture($, source, pane) : picture
}

const countImages = (tree: RenderChildren): number => {
  if (Array.isArray(tree)) return tree.reduce((count, child) => count + countImages(child), 0)
  if (!tree || typeof tree !== 'object' || !('type' in tree)) return 0
  if (tree.type === 'Image') return 1
  return 'children' in tree ? countImages(tree.children as RenderChildren) : 0
}

const withPictures = (lines: string[], blocks: Block[], drawn: Picture[], showsPictures: boolean) => {
  let replyBytes = 0
  let pictureCount = 0
  const output: string[] = []
  let nextLine = 0
  blocks.forEach(({ firstLine, lastLine }, index) => {
    const picture = drawn[index]!
    output.push(...lines.slice(nextLine, firstLine))
    nextLine = lastLine + 1
    if ('path' in picture && showsPictures && replyBytes + picture.sizeBytes <= MAX_REPLY_BYTES) {
      replyBytes += picture.sizeBytes
      pictureCount++
      output.push('', `![Diagram](${picture.path})`, '')
      return
    }
    output.push(...lines.slice(firstLine, nextLine))
    if ('path' in picture && !showsPictures) return
    const reason = 'path' in picture ? 'the pictures of this reply are larger than 2 MB' : picture.reason
    output.push('', `\`${reason.replace(/`/g, "'")}\``, '')
  })
  output.push(...lines.slice(nextLine))
  return { text: output.join('\n'), pictureCount }
}

export const register: Register = on => {
  on('ui.render', { component: 'AssistantMessage', surface: 'terminal' }, async ($, e, next) => {
    const lines = e.props.text.split('\n')
    const blocks = findDiagrams(lines)
    if (blocks.length === 0) return next(e)

    const columns = e.viewport?.columns
    const pane = columns ? ['--columns', String(columns), '--rows', String(PICTURE_ROWS)] : []
    const drawn = await Promise.all(blocks.map(block => pictureOf($, block.source, pane)))
    const { text, pictureCount } = withPictures(lines, blocks, drawn, true)
    const reply = await next({ ...e, props: { ...e.props, text } })
    if (countImages(reply) >= pictureCount) return reply
    // Prismantis draws only the alt text if the terminal cannot show pictures.
    return next({ ...e, props: { ...e.props, text: withPictures(lines, blocks, drawn, false).text } })
  })
}
