import { expect, test } from 'claude-code/testing'
import type { On, ProcessRunResult } from 'claude-code'

const FLOW = 'flowchart LR\n  a --> b'
const fence = (source: string, marker = '```') => `${marker}mermaid\n${source}\n${marker}`

const PIXEL = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='

const whole = { isStdoutTruncated: false, isStderrTruncated: false }
const drawn: ProcessRunResult = { ...whole, exitCode: 0, stdout: '/cache/a.png\n', stderr: '' }
const failed: ProcessRunResult = { ...whole, exitCode: 1, stdout: '', stderr: 'diagram-renderer: Mermaid failed: Parse error on line 2 `x`\n' }

const MISSING_THEME = 'diagram-renderer: cannot read the theme file'

function fakeSession(on: On, result: ProcessRunResult | (() => ProcessRunResult), showsPictures = true) {
  const session = { sources: [] as (string | undefined)[], panes: [] as string[], texts: [] as string[], theme: 'dracula' as string | null, state: undefined as string | undefined }
  on('env.get', (_, e) => ({ value: { HOME: '/home/me', XDG_STATE_HOME: session.state }[e.name] }))
  on('fs.read', (_, e) => {
    if (e.path !== `${session.state || '/home/me/.local/state'}/theme/active.json` || session.theme === null) throw new Error(`no file ${e.path}`)
    return { value: session.theme }
  })
  on('fs.stat', () => ({ value: { kind: 'file', size: 900_000, mtimeMs: 0, isLink: false } }))
  on('process.run', (_, e) => {
    session.sources.push(e.init?.stdin)
    session.panes.push(e.argv.slice(1).join(' '))
    return { value: typeof result === 'function' ? result() : result }
  })
  on('ui.render', { component: 'AssistantMessage' }, ($, e) => {
    session.texts.push(e.props.text)
    const { Box, Image, Text } = $.ui.resolve({ surface: 'terminal', component: 'AssistantMessage' })
    const count = showsPictures ? (e.props.text.match(/!\[Diagram\]/g)?.length ?? 0) : 0
    const images = Array.from({ length: count }, (_, index) =>
      Image({ key: `image${index}`, source: { png: PIXEL }, columns: 1, rows: 1, alt: 'Diagram' }))
    return Box({ children: [Text({ children: 'reply' }), Box({ children: images })] })
  })
  return session
}

const reply = (text: string) =>
  ({
    plugin: 'claude-code',
    component: 'AssistantMessage',
    surface: 'terminal',
    requestId: 'r1',
    props: { text, isFirstOfReply: true },
  }) as const

test('puts a picture in place of a diagram', async ($, on) => {
  const session = fakeSession(on, drawn)

  await $.ui.mount(reply(`Before.\n\n${fence(FLOW)}\nAfter.`))

  expect(session.sources).toEqual([FLOW])
  expect(session.texts).toEqual(['Before.\n\n\n![Diagram](/cache/a.png)\n\nAfter.'])
})

test('draws every Mermaid block', async ($, on) => {
  const session = fakeSession(on, drawn)
  const sources = ['classDiagram\n  x', 'xychart-beta\n  bar [1]', 'mindmap\n  x', '---\ntitle: T\n---\npie\n  "a": 1', 'unknown-beta\n  x']

  await $.ui.mount(reply(sources.map(source => fence(source)).join('\n\n')))

  expect(session.sources).toEqual(sources)
})

test('keeps the text version of a diagram that nothing can draw, with the reason', async ($, on) => {
  const session = fakeSession(on, failed)

  await $.ui.mount(reply(fence(FLOW)))

  expect(session.texts).toEqual([`${fence(FLOW)}\n\n\`Mermaid failed: Parse error on line 2 'x'\`\n`])
})

test('keeps the text version when the terminal shows no pictures', async ($, on) => {
  const session = fakeSession(on, drawn, false)

  await $.ui.mount(reply(fence(FLOW)))

  expect(session.texts.at(-1)).toBe(fence(FLOW))
})

test('leaves a diagram inside another fence, and an open one', async ($, on) => {
  const session = fakeSession(on, drawn)
  const text = `\`\`\`\`markdown\n${fence(FLOW)}\n\`\`\`\`\n\n~~~\n${fence(FLOW)}\n~~~\n\n\`\`\`mermaid\n${FLOW}`

  await $.ui.mount(reply(text))

  expect(session.sources).toEqual([])
  expect(session.texts).toEqual([text])
})

test('draws a diagram once for many redraws', async ($, on) => {
  const session = fakeSession(on, drawn)

  await $.ui.mount(reply(fence(FLOW)))
  await $.ui.mount({ ...reply(fence(FLOW)), requestId: 'r2' })

  expect(session.sources.length).toBe(1)
  expect(session.texts.length).toBe(2)
})

test('asks for a new picture after a switch of the theme', async ($, on) => {
  const session = fakeSession(on, drawn)

  await $.ui.mount(reply(fence(FLOW)))
  session.theme = 'alucard'
  await $.ui.mount({ ...reply(fence(FLOW)), requestId: 'r2' })

  expect(session.sources).toEqual([FLOW, FLOW])
  expect(session.panes).toEqual(['--theme dracula', '--theme alucard'])
})

test('reads the theme from XDG_STATE_HOME', async ($, on) => {
  const session = fakeSession(on, drawn)
  session.state = '/state'

  await $.ui.mount(reply(fence(FLOW)))

  expect(session.panes).toEqual(['--theme dracula'])
})

test('shows the reason of the renderer when there is no theme file, and draws after a fix', async ($, on) => {
  const session = fakeSession(on, () =>
    session.theme === null ? { ...failed, stderr: `${MISSING_THEME}\n` } : drawn)
  session.theme = null

  await $.ui.mount(reply(fence(FLOW)))
  session.theme = 'dracula'
  await $.ui.mount({ ...reply(fence(FLOW)), requestId: 'r2' })

  expect(session.texts[0]).toContain('`cannot read the theme file`')
  expect(session.texts[1]).toContain('![Diagram](/cache/a.png)')
})

test('draws again for another pane width', async ($, on) => {
  const session = fakeSession(on, drawn)

  await $.ui.mount({ ...reply(fence(FLOW)), viewport: { columns: 104, rows: 68 } })
  await $.ui.mount({ ...reply(fence(FLOW)), requestId: 'r2', viewport: { columns: 209, rows: 84 } })

  expect(session.panes).toEqual(['--columns 104 --rows 60 --theme dracula', '--columns 209 --rows 60 --theme dracula'])
})

test('keeps the pictures of one reply below the limit of Claude Code', async ($, on) => {
  const session = fakeSession(on, drawn)
  const texts = ['a', 'b', 'c'].map(name => fence(`flowchart LR\n  ${name}`))

  await $.ui.mount(reply(texts.join('\n')))

  expect(session.texts[0]!.match(/!\[Diagram\]/g)?.length).toBe(2)
  expect(session.texts[0]).toContain(`${texts[2]}\n\n\`the pictures of this reply are larger than 2 MB\``)
})

test('draws again after Claude Code cancels a drawing', async ($, on) => {
  const session = fakeSession(on, () => {
    if (session.sources.length === 1) throw new Error('aborted')
    return drawn
  })

  await $.ui.mount(reply(fence(FLOW)))

  expect(session.sources).toEqual([FLOW, FLOW])
  expect(session.texts).toEqual(['\n![Diagram](/cache/a.png)\n'])
})
