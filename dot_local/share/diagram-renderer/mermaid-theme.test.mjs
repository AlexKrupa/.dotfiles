// Tests for the look of the pictures that Mermaid draws. They need `mmdc`, Chrome, and ImageMagick.
//
// Run: bun test ~/.local/share/diagram-renderer/

import { afterAll, describe, expect, test } from 'bun:test'
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { DRACULA, writeTheme } from './fixtures/themes.mjs'

const TOOL = join(import.meta.dir, '../../bin/diagram-renderer')
const root = mkdtempSync(join(tmpdir(), 'mermaid-theme-'))
const SLOW = 30_000
const { purple: PURPLE, cyan: CYAN, orange: ORANGE } = DRACULA.palette

// Types that D2 draws come to Mermaid only when D2 fails.
writeFileSync(join(root, 'd2'), '#!/bin/sh\necho broken >&2; exit 1\n', { mode: 0o755 })

writeTheme(join(root, 'state'), DRACULA)

afterAll(() => rmSync(root, { recursive: true }))

const run = (source, format = 'png') => {
  const { exitCode, stdout, stderr } = Bun.spawnSync([TOOL, '--format', format], {
    stdin: Buffer.from(source),
    env: {
      ...process.env,
      PATH: `${root}:${process.env.PATH}`,
      XDG_CACHE_HOME: join(root, 'cache'),
      XDG_STATE_HOME: join(root, 'state'),
    },
  })
  return { exitCode, stdout: stdout.toString(), stderr: stderr.toString() }
}

const draw = (source, format) => {
  const { exitCode, stdout, stderr } = run(source, format)
  expect({ exitCode, stderr }).toEqual({ exitCode: 0, stderr: '' })
  return stdout.trim()
}

const drawSvg = source => {
  const svg = readFileSync(draw(source, 'svg'), 'utf8')
  expect(svg).not.toContain('d2-svg')
  return svg
}

const share = (png, ...operations) => {
  const { stdout } = Bun.spawnSync(['magick', png, '-alpha', 'off', ...operations, '-format', '%[fx:mean]', 'info:'])
  return Number(stdout.toString())
}
const blackShare = png => 1 - share(png, '-colorspace', 'gray', '-threshold', '6%')
const colorShare = (png, color) => share(png, '-fuzz', '5%', '-fill', 'black', '+opaque', color, '-fill', 'white', '-opaque', color)

/** Bars behind a line. */
const PALE_PURPLE = '#5c4f7a'

const KEPT = {
  'xychart-beta': ['xychart-beta\n  x-axis [Jan, Feb]\n  bar [1, 2]\n  line [2, 1]', [PALE_PURPLE, CYAN]],
  'xychart-beta with only bars': ['xychart-beta\n  x-axis [Jan, Feb]\n  bar [1, 2]', [PURPLE]],
  pie: ['pie\n  title Causes\n  "Disk" : 2\n  "Network" : 1', [PURPLE, CYAN]],
  gantt: ['gantt\n  dateFormat YYYY-MM-DD\n  section Build\n    Plan :2024-01-01, 9d\n    API :crit, 2024-01-01, 9d\n    App :active, 2024-01-05, 9d\n    Docs :done, 2024-01-05, 9d', [PURPLE, CYAN]],
  quadrantChart: ['quadrantChart\n  x-axis Low --> High\n  y-axis Few --> Many\n  quadrant-1 Expand\n  Alpha: [0.3, 0.6]', [PURPLE, CYAN]],
  'sankey-beta': ['sankey-beta\n\nCoal,Power,3\nPower,Homes,3', [PURPLE, CYAN, ORANGE]],
  'radar-beta': ['radar-beta\n  axis a["Speed"], b["Size"], c["Cost"]\n  curve x["One"]{1, 2, 3}\n  curve y["Two"]{3, 1, 2}', [PURPLE, CYAN]],
  'treemap-beta': ['treemap-beta\n"Code"\n  "Kotlin": 3\n"Images"\n  "Icons": 2', [PURPLE, CYAN]],
  'venn-beta': ['venn-beta\n  set A["Front"]\n  set B["Back"]\n  union A,B["Both"]', [PURPLE, CYAN]],
  'wardley-beta': ['wardley-beta\ntitle Shop\nanchor Public [0.9, 0.7]\ncomponent Tea [0.6, 0.6]\nPublic -> Tea\nevolve Tea 0.8\nannotations [0.05, 0.05]\nannotation 1,[0.4, 0.4] "Standard"', [PURPLE, ORANGE]],
}

const FALLBACK = {
  timeline: 'timeline\n  section Early\n    2022 : Founded\n  section Late\n    2024 : Launch',
  kanban: 'kanban\n  todo[To do]\n    a[Write]\n  done[Done]\n    b[Read]',
  'treeView-beta': 'treeView-beta\n  "app"\n    "src"',
  C4Context: 'C4Context\n  Person(a, "Customer")\n  System(b, "Web app")\n  Rel(a, b, "Uses")',
  gitGraph: 'gitGraph\n  commit id: "one"\n  branch dev\n  commit id: "two"',
  mindmap: 'mindmap\n  root((Release))\n    Code\n      Kotlin\n    Tests',
  classDiagram: 'classDiagram\n  class Cart {\n    +add(Item) void\n  }\n  Cart --> Item : has',
  flowchart: 'flowchart LR\n  a[One] -->|then| b[Two]',
  'stateDiagram-v2': 'stateDiagram-v2\n  One --> Two : then',
}

describe('types that only Mermaid draws', () => {
  for (const [type, [source, colors]] of Object.entries(KEPT)) {
    test(`draws ${type} in the colors and the font of D2`, () => {
      const svg = drawSvg(source)
      const png = draw(source, 'png')

      for (const color of colors) expect(colorShare(png, color)).toBeGreaterThan(0.00005)
      expect(blackShare(png)).toBeLessThan(0.0005)
      expect(svg).toContain('url("data:font/woff2;base64,')
      expect(svg).toContain('SIL OPEN FONT LICENSE')
    }, SLOW)
  }

  test('keeps the colors of the frontmatter', () => {
    const chart = values => `---\nconfig:\n  themeVariables:\n${values}\n---\n`

    const bars = drawSvg(`${chart('    xyChart:\n      plotColorPalette: "#123abc"')}${KEPT['xychart-beta'][0]}`)
    const slices = drawSvg(`${chart('    pie1: "#123abc"')}${KEPT.pie[0]}`)

    expect(bars).toContain('fill="#123abc"')
    expect(slices).toContain('fill="#123abc"')
    expect(slices).toContain(`fill="${CYAN}"`)
  }, SLOW)
})

describe('types that Mermaid draws when D2 fails', () => {
  for (const [type, source] of Object.entries(FALLBACK)) {
    test(`draws ${type} without black parts and in the font of D2`, () => {
      expect(drawSvg(source)).toContain('url("data:font/woff2;base64,')
      expect(blackShare(draw(source, 'png'))).toBeLessThan(0.0005)
    }, SLOW)
  }
})

test('fails with the line of an error in the source, and draws no error picture', () => {
  for (const source of ['pie\n  "a" 1\n', 'railroad-peg-beta\n  a = b\n']) {
    const { exitCode, stdout, stderr } = run(source)

    expect({ exitCode, stdout }).toEqual({ exitCode: 1, stdout: '' })
    expect(stderr).toContain('line 2')
  }
}, SLOW)
