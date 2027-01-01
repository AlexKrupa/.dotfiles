// Tests for the colors of the active theme in the pictures. They need `d2`, `mmdc`, Chrome, and ImageMagick.
//
// Run: cd ~/.local/share/diagram-renderer && bun test ./theme.test.mjs

import { afterAll, describe, expect, test } from 'bun:test'
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { ALUCARD, CATPPUCCIN_MOCHA, DRACULA, SAME_RED, SAME_RED_DARK, SAME_RED_LIGHT, writeTheme } from './fixtures/themes.mjs'

const TOOL = join(import.meta.dir, '../../bin/diagram-renderer')
const SAMPLES = join(import.meta.dir, 'samples')
const root = mkdtempSync(join(tmpdir(), 'theme-'))
const state = join(root, 'state')
const SLOW = 30_000

const withoutD2 = join(root, 'without-d2')
await Bun.write(join(withoutD2, 'd2'), '#!/bin/sh\necho broken >&2; exit 1\n', { mode: 0o755 })

afterAll(() => rmSync(root, { recursive: true }))

const run = (source, { format = 'svg', path = process.env.PATH, args = [] } = {}) => {
  const { exitCode, stdout, stderr } = Bun.spawnSync([TOOL, '--format', format, ...args], {
    stdin: Buffer.from(source),
    env: { ...process.env, PATH: path, XDG_CACHE_HOME: join(root, 'cache'), XDG_STATE_HOME: state },
  })
  return { exitCode, stdout: stdout.toString().trim(), stderr: stderr.toString() }
}

const draw = (theme, source, options) => {
  writeTheme(state, theme)
  const { exitCode, stdout, stderr } = run(source, options)
  expect({ exitCode, stderr }).toEqual({ exitCode: 0, stderr: '' })
  return stdout
}

const FLOW = 'flowchart LR\n  subgraph Frame\n    a --> b\n  end\n'
const PIE = 'pie\n  "Disk" : 2\n  "Network" : 1\n'

describe('palettes', () => {
  for (const theme of [DRACULA, CATPPUCCIN_MOCHA, ALUCARD]) {
    test(`draws with the colors of ${theme.theme}`, () => {
      const { background, foreground, comment, purple, cyan } = theme.palette
      const flow = readFileSync(draw(theme, FLOW), 'utf8')
      const pie = readFileSync(draw(theme, PIE), 'utf8')

      expect(flow).toContain('d2-svg')
      for (const color of [background, foreground, comment, purple]) expect(flow).toContain(`"${color}"`)
      for (const color of [purple, cyan]) expect(pie).toContain(`fill="${color}"`)
    }, SLOW)
  }

  test('replaces the portable colors of changes', () => {
    const source = `flowchart LR
      a:::added --> b:::removed --> c:::changed --> d:::affected
      classDef added stroke:#2da44e
      classDef removed stroke:#cf222e
      classDef changed stroke:#d4a72c
      classDef affected stroke:#e16f24`
    for (const theme of [CATPPUCCIN_MOCHA, ALUCARD]) {
      const svg = readFileSync(draw(theme, source), 'utf8')

      const { green, red, yellow, orange } = theme.palette
      for (const color of [green, red, yellow, orange]) expect(svg).toContain(`stroke="${color}"`)
    }
  })

  test('keeps the colors of the author, and makes their text readable', () => {
    const svg = readFileSync(draw(ALUCARD, 'flowchart LR\n  a[Dark]\n  b[Light]\n  style a fill:#123456\n  style b fill:#fedcba'), 'utf8')
    const textColor = text => svg.match(new RegExp(`<text [^>]*fill="([^"]*)"[^>]*>${text}<`))[1]

    for (const color of ['#123456', '#fedcba']) expect(svg).toContain(color)
    expect([textColor('Dark'), textColor('Light')]).toEqual([ALUCARD.palette.background, ALUCARD.palette.foreground])
  })
})

describe('fixed colors', () => {
  const MERMAID_ONLY = {
    xychart: 'xychart-beta\n  title T\n  x-axis [Jan, Feb]\n  bar [1, 2]\n  line [2, 1]',
    pie: PIE,
    gantt: 'gantt\n  dateFormat YYYY-MM-DD\n  section Build\n    Plan :2024-01-01, 9d\n    API :crit, 2024-01-01, 9d\n    App :active, 2024-01-05, 9d\n    Docs :done, 2024-01-05, 9d',
    quadrant: 'quadrantChart\n  x-axis Low --> High\n  y-axis Few --> Many\n  quadrant-1 Expand\n  Alpha: [0.3, 0.6]',
    sankey: 'sankey-beta\n\nCoal,Power,3\nPower,Homes,3',
    radar: 'radar-beta\n  axis a["Speed"], b["Size"], c["Cost"]\n  curve x["One"]{1, 2, 3}\n  curve y["Two"]{3, 1, 2}',
    treemap: 'treemap-beta\n"Code"\n  "Kotlin": 3\n"Images"\n  "Icons": 2',
    venn: 'venn-beta\n  set A["Front"]\n  set B["Back"]\n  union A,B["Both"]',
    wardley: 'wardley-beta\ntitle Shop\nanchor Public [0.9, 0.7]\ncomponent Tea [0.6, 0.6]\nPublic -> Tea\nevolve Tea 0.8\nannotations [0.05, 0.05]\nannotation 1,[0.4, 0.4] "Standard"',
  }
  // The star is an emoji, and the other lines have colors of the author.
  const withoutOwnColors = source => source.replace(/★ ?/g, '').replace(/^.*(fill:#|\$borderColor).*$/gm, '')
  const samples = readdirSync(SAMPLES).map(file => [file, withoutOwnColors(readFileSync(join(SAMPLES, file), 'utf8'))])

  const redRange = png => {
    const format = '%[fx:round(255*minima)] %[fx:round(255*maxima)]'
    const { stdout } = Bun.spawnSync(['magick', png, '-alpha', 'off', '-channel', 'R', '-separate', '-format', format, 'info:'])
    return stdout.toString().split(' ').map(Number)
  }
  const expectOnlyThemeColors = (theme, source, options) => {
    const [lowest, highest] = redRange(draw(theme, source, { ...options, format: 'png' }))
    // Transparent parts and smooth edges are rounded.
    expect(lowest).toBeGreaterThanOrEqual(SAME_RED - 2)
    expect(highest).toBeLessThanOrEqual(SAME_RED + 2)
  }

  for (const theme of [SAME_RED_DARK, SAME_RED_LIGHT]) {
    for (const [name, source] of samples) {
      test(`has none in ${name}, from D2 and from Mermaid, in ${theme.appearance} mode`, () => {
        expectOnlyThemeColors(theme, source)
        expectOnlyThemeColors(theme, source, { path: `${withoutD2}:${process.env.PATH}` })
      }, SLOW)
    }
    for (const [name, source] of Object.entries(MERMAID_ONLY)) {
      test(`has none in a ${name} diagram in ${theme.appearance} mode`, () => expectOnlyThemeColors(theme, source), SLOW)
    }
  }
})

test('gives a new picture after a switch, and the first one after switching back', () => {
  for (const source of [FLOW, PIE]) {
    const first = draw(DRACULA, source)
    const second = draw(ALUCARD, source)

    expect(second).not.toBe(first)
    expect(readFileSync(second, 'utf8')).not.toBe(readFileSync(first, 'utf8'))
    expect(draw(DRACULA, source)).toBe(first)
  }
}, SLOW)

test('draws with the theme of the caller, also after a switch', () => {
  const dark = draw(DRACULA, FLOW)
  writeTheme(state, ALUCARD)

  expect(run(FLOW, { args: ['--theme', JSON.stringify(DRACULA)] }).stdout).toBe(dark)
}, SLOW)

describe('theme file', () => {
  const file = join(state, 'theme/active.json')
  const source = 'flowchart LR\n  only --> here\n'

  test('fails with the reason if it is missing or invalid, and works after a fix', () => {
    writeTheme(state, DRACULA)
    rmSync(file)
    expect(run(source)).toMatchObject({ exitCode: 1, stdout: '', stderr: expect.stringContaining(`cannot read the theme file ${file}`) })

    const { red, ...rest } = DRACULA.palette
    const reasons = {
      '{ "theme"': 'cannot read the theme file',
      null: 'has no valid appearance',
      [JSON.stringify({ ...DRACULA, appearance: 'auto' })]: 'has no valid appearance',
      [JSON.stringify({ ...DRACULA, palette: { ...rest, green: 'green' } })]: 'has no valid color for green, red',
    }
    for (const [content, reason] of Object.entries(reasons)) {
      writeFileSync(file, content)
      const { exitCode, stdout, stderr } = run(source)
      expect({ exitCode, stdout }).toEqual({ exitCode: 1, stdout: '' })
      expect(stderr).toMatch(/^diagram-renderer: [^\n]+\n$/)
      expect(stderr).toContain(reason)
    }

    expect(existsSync(draw(DRACULA, source))).toBe(true)
  })
})
