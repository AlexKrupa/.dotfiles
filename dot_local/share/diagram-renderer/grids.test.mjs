// Tests for the types that D2 draws in a grid. They need `d2`, and `mmdc` and Chrome for the fallback.
//
// Run: bun test ~/.local/share/diagram-renderer/grids.test.mjs

import { afterAll, describe, expect, test } from 'bun:test'
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { DRACULA, writeTheme } from './fixtures/themes.mjs'

const TOOL = join(import.meta.dir, '../../bin/diagram-renderer')
const SAMPLES = join(import.meta.dir, 'samples')
const root = mkdtempSync(join(tmpdir(), 'diagram-renderer-grids-'))
const { green: GREEN, red: RED } = DRACULA.palette

writeTheme(join(root, 'state'), DRACULA)

afterAll(() => rmSync(root, { recursive: true }))

const drawSvg = (source, { args = [], cache = 'cache' } = {}) => {
  const { exitCode, stdout, stderr } = Bun.spawnSync([TOOL, '--format', 'svg', ...args], {
    stdin: Buffer.from(source),
    env: { ...process.env, XDG_CACHE_HOME: join(root, cache), XDG_STATE_HOME: join(root, 'state') },
  })
  expect({ exitCode, stderr: stderr.toString() }).toEqual({ exitCode: 0, stderr: '' })
  return readFileSync(stdout.toString().trim(), 'utf8')
}

const failureOf = svg => svg.replace(/<\/tspan><tspan[^>]*>/g, ' ').match(/D2 failed[^<]*/)?.[0]

const drawD2Svg = (source, options) => {
  const svg = drawSvg(source, options)
  expect(failureOf(svg)).toBeUndefined()
  expect(svg).toContain('d2-svg')
  return svg
}

/** All visible text, with the lines of one label next to each other. */
const textsOf = svg => [...svg.matchAll(/<text[^>]*>(.*?)<\/text>/gs)]
  .map(([, content]) => content.replace(/<\/tspan>\s*<tspan/g, '</tspan> <tspan').replace(/<[^>]*>/g, '')
    .replace(/&#(\d+);/g, (_, code) => String.fromCodePoint(code)).replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&'))

const positionOf = (svg, text) => {
  const match = svg.match(new RegExp(`<text x="([\\d.-]+)" y="([\\d.-]+)"[^>]*>(?:<tspan[^>]*>)?${text}<`))
  expect(match, `no text ${text}`).not.toBeNull()
  return { x: Number(match[1]), y: Number(match[2]) }
}

const positionsOf = (svg, ...texts) => texts.map(text => positionOf(svg, text))

describe('samples', () => {
  const samples = ['block', 'architecture', 'packet', 'kanban', 'timeline', 'journey', 'eventmodeling', 'cynefin', 'git']
  for (const name of samples) {
    test(`draws ${name} with D2`, () => {
      drawD2Svg(readFileSync(join(SAMPLES, `${name}.mmd`), 'utf8'))
    })
  }
})

describe('block', () => {
  test('keeps the columns, the empty cells, and the widths of the source', () => {
    const svg = drawD2Svg('block\n  columns 3\n  a["Aa"] space b["Bb"]\n  c["Cc"]:2 d["Dd"]')
    const [a, b, c, d] = positionsOf(svg, 'Aa', 'Bb', 'Cc', 'Dd')

    expect(a.y).toBe(b.y)
    expect(c.y).toBeGreaterThan(a.y)
    expect(d).toEqual({ x: b.x, y: c.y })
    expect(c.x).toBeGreaterThan(a.x)
    expect(c.x).toBeLessThan(d.x)
  })

  test('draws blocks in blocks, arrows, and colored lines', () => {
    const svg = drawD2Svg('block-beta\n  columns 1\n  block:g["Group"]\n    a\n    b\n  end\n  go<["next"]>(down)\n  c\n  a -- "+ adds" --> c\n  b -- "- drops" --> c')

    expect(textsOf(svg)).toEqual(expect.arrayContaining(['Group', 'next ↓', '+ adds', '- drops']))
    expect(svg).toContain(`stroke="${GREEN}"`)
    expect(svg).toContain(`stroke="${RED}"`)
  })

  test('applies classes and styles', () => {
    const svg = drawD2Svg('block\n  a b\n  classDef hot fill:#123456\n  class a hot\n  style b stroke:#abcdef')

    expect(svg).toContain('#123456')
    expect(svg).toContain('#abcdef')
  })

  test('leaves a shape that D2 does not have to Mermaid', () => {
    expect(failureOf(drawSvg('block\n  a[/"x"\\]'))).toContain('trapezoid')
  }, 20_000)
})

describe('architecture', () => {
  const services = names => names.map(name => `  service ${name.toLowerCase()}(server)[${name}]`).join('\n')

  test('puts each service at the side that the source gives', () => {
    const svg = drawD2Svg(`architecture-beta\n${services(['Aa', 'Bb', 'Cc', 'Dd'])}\n  aa:L -- R:bb\n  aa:B -- T:cc\n  cc:R -- T:dd`)
    const [a, b, c, d] = positionsOf(svg, 'Aa', 'Bb', 'Cc', 'Dd')

    expect(b.x).toBeLessThan(a.x)
    expect(c.y).toBeGreaterThan(a.y)
    expect(d.x).toBeGreaterThan(c.x)
    expect(d.y).toBeGreaterThan(c.y)
  })

  test('draws all services that are at the same side of another one', () => {
    const svg = drawD2Svg(`architecture-beta\n${services(['Aa', 'Bb', 'Cc'])}\n  aa:R -- L:bb\n  aa:R -- L:cc`)
    const [a, b, c] = positionsOf(svg, 'Aa', 'Bb', 'Cc')

    expect(Math.min(b.x, c.x)).toBeGreaterThan(a.x)
    expect(b.y).not.toBe(c.y)
  })

  test('places groups by the lines between their services', () => {
    const svg = drawD2Svg('architecture-beta\n  group one(cloud)[One]\n  group two(cloud)[Two]\n  service a(server)[Aa] in one\n  service b(server)[Bb] in two\n  a:L -- R:b')
    const [one, two] = positionsOf(svg, 'One', 'Two')

    expect(two.x).toBeLessThan(one.x)
  })

  test('draws groups whose services want different sides', () => {
    drawD2Svg('architecture-beta\n  group g(cloud)[One]\n  group h(cloud)[Two]\n  service a(server)[Aa] in g\n  service b(server)[Bb] in g\n  service c(server)[Cc] in h\n  service d(server)[Dd] in h\n  a:R -- L:c\n  b:R -- B:d')
  })

  test('loads no icon from the network, and shows the name of an unknown icon', () => {
    const svg = drawD2Svg('architecture-beta\n  service a(logos:aws-lambda)[Lambda]\n  service b(disk)[Disk]\n  service c(database)[Store]')
    const addresses = [...svg.matchAll(/<image[^>]*href="([^"]*)"/g)].map(([, address]) => address)

    expect(textsOf(svg)).toContain('Lambda (logos:aws-lambda)')
    expect(addresses.length).toBe(1)
    expect(addresses.every(address => address.startsWith('data:'))).toBe(true)
  })

  test('leaves sides that contradict each other to Mermaid', () => {
    const svg = drawSvg(`architecture-beta\n${services(['Aa', 'Bb', 'Cc'])}\n  aa:L -- R:bb\n  bb:L -- R:cc\n  cc:L -- R:aa`)

    expect(failureOf(svg)).toContain('no place for')
  }, 20_000)
})

test('packet: the fields have bit numbers and widths in proportion', () => {
  const svg = drawD2Svg('packet\n0-7: "Type"\n8-31: "Body"\n+1: "URG"')
  const widths = [...svg.matchAll(/<rect[^>]* width="([\d.]+)"/g)].map(([, width]) => Number(width))

  expect(textsOf(svg)).toEqual(expect.arrayContaining(['0-7', '8-31', '32', 'Type', 'Body', 'U R G']))
  const type = widths.find(width => widths.some(other => Math.abs(other - 3 * width) <= 3))
  expect(type).toBeDefined()
})

test('packet: a diagram without fields shows its title', () => {
  expect(textsOf(drawD2Svg('packet\n  title Empty'))).toEqual(['Empty'])
})

test('kanban: a card shows its ticket, person, and priority', () => {
  const svg = drawD2Svg('kanban\n  Todo\n    a[Docs]@{ ticket: "T-1", assigned: "alex", priority: "Very High" }\n  Done')

  expect(textsOf(svg)).toEqual(expect.arrayContaining(['Todo', 'Docs T-1 · @alex · Very High', 'Done']))
  expect(svg).toContain(`stroke="${RED}"`)
})

test('kanban: a card shows the name of its icon, and formatted text goes to Mermaid', () => {
  expect(textsOf(drawD2Svg('kanban\n  Todo\n    a[Docs]@{ icon: "bug" }'))).toContain('Docs (bug)')
  expect(failureOf(drawSvg('kanban\n  Todo\n    a[Some **bold** text]'))).toContain('formatted text')
}, 20_000)

describe('timeline', () => {
  const source = direction => `timeline${direction}\n  title History\n  section Early\n  2002 : Aa : Bb\n  section Early\n  2004 : Cc`

  test('has time from left to right, or from top to bottom with TD', () => {
    const wide = drawD2Svg(source(''))
    const high = drawD2Svg(source(' TD'))

    const [first, second, event] = positionsOf(wide, '2002', '2004', 'Bb')
    expect(first.y).toBe(second.y)
    expect(event.x).toBe(first.x)
    const [top, bottom] = positionsOf(high, '2002', '2004')
    expect(top.x).toBe(bottom.x)
  })

  test('keeps the title and two sections with the same name', () => {
    const texts = textsOf(drawD2Svg(source('')))

    expect(texts).toContain('History')
    expect(texts.filter(text => text === 'Early')).toHaveLength(2)
  })

  test('tells that Mermaid drops the text after a number sign', () => {
    expect(failureOf(drawSvg('timeline\n  PR #12 : merged'))).toContain('drops the text after #')
  }, 20_000)
})

test('journey: a task shows its score and its people', () => {
  const svg = drawD2Svg('journey\n  title Day\n  section Work\n    Tea: 5: Me, Cat\n    Code: 1: Me')

  expect(textsOf(svg)).toEqual(expect.arrayContaining(['Day', 'Work', 'Tea', '5', 'Me Cat', 'Code', '1']))
  expect(positionOf(svg, '5').x).toBe(positionOf(svg, 'Tea').x)
})

describe('event modeling', () => {
  const source = 'eventmodeling\ntf 01 ui Cart\ntf 02 cmd Shop.Add [[D]]\ntf 03 evt Added { n: 7 }\ndata D {\n  id: 1\n}\nnote 03 {\n  Once\n}\ngwt 02 given evt Cart then evt Added\n'

  test('has one lane for each kind, and the frames in order of time', () => {
    const svg = drawD2Svg(source)
    const [cart, add, added] = positionsOf(svg, 'Cart', 'Add', 'Added')

    expect(cart.x).toBeLessThan(add.x)
    expect(add.x).toBeLessThan(added.x)
    expect(cart.y).toBeLessThan(add.y)
    expect(add.y).toBeLessThan(added.y)
  })

  test('shows namespaces, data, notes, and scenarios', () => {
    const texts = textsOf(drawD2Svg(source)).join('\n').replace(/\u00a0/g, ' ')

    for (const text of ['Command/Read Model Shop', 'id: 1', 'n: 7', 'Once', 'given Cart then Added']) expect(texts).toContain(text)
  })
})

test('event modeling: data with dollar signs and bars stays as it is', () => {
  const data = 'price: $5 ${d2-config.theme-overrides.N7} \\${x} |||'
  const texts = textsOf(drawD2Svg(`eventmodeling\ntf 01 ui Cart { ${data} }`))

  expect(texts.join('\n').replace(/\u00a0/g, ' ').replace(/\u200b/g, '')).toContain(data)
})

test('cynefin: the domains have their places, items, and lines', () => {
  const svg = drawD2Svg('cynefin-beta\n  complex\n    "Market"\n  clear\n    "Password"\n  complex --> clear : "+ learn"')
  const [complex, complicated, chaotic, clear] = positionsOf(svg, 'Complex', 'Complicated', 'Chaotic', 'Clear')

  expect(complex.y).toBe(complicated.y)
  expect(chaotic.y).toBe(clear.y)
  expect(chaotic.y).toBeGreaterThan(complex.y)
  expect(textsOf(svg)).toEqual(expect.arrayContaining(['Market', 'Password', 'Confusion', '+ learn']))
  expect(svg).toContain(`stroke="${GREEN}"`)
})

describe('git graph', () => {
  const source = direction => `gitGraph ${direction}:\n  commit id: "a = 1" tag: "v1"\n  branch dev\n  commit\n  commit id: "two" type: REVERSE\n  checkout main\n  cherry-pick id: "two"\n  merge dev id: "join"`

  test('has one lane for each branch, in the direction of the source', () => {
    const [main, dev, first, last] = positionsOf(drawD2Svg(source('LR')), 'main', 'dev', 'a = 1', 'join')
    expect(main.x).toBeLessThan(first.x)
    expect(dev.y).toBeGreaterThan(main.y)
    expect(last.x).toBeGreaterThan(first.x)

    const [topMain, topDev, top, bottom] = positionsOf(drawD2Svg(source('TB')), 'main', 'dev', 'a = 1', 'join')
    expect(topMain.y).toBe(topDev.y)
    expect(bottom.y).toBeGreaterThan(top.y)

    const [oldest, newest] = positionsOf(drawD2Svg(source('BT')), 'a = 1', 'join')
    expect(newest.y).toBeLessThan(oldest.y)
  })

  test('shows tags, commit types, and cherry-picks', () => {
    expect(textsOf(drawD2Svg(source('LR')))).toEqual(expect.arrayContaining(['v1', '✕', 'two', 'cherry-pick:two']))
  })

  test('gives the same picture each time, without the random ids', () => {
    const [first, second] = ['one', 'two'].map(cache => drawD2Svg(source('LR'), { cache }))

    expect(first).toBe(second)
    expect(textsOf(first).some(text => /^\d+-[0-9a-f]{7}$/.test(text))).toBe(false)
  })

  test('leaves two commits with the same id to Mermaid', () => {
    expect(failureOf(drawSvg('gitGraph\n  commit id: "a"\n  commit id: "a"'))).toContain('same id')
  }, 20_000)
})

test('turns a long git graph that does not fit in the pane', () => {
  const source = `gitGraph\n${Array.from({ length: 14 }, (_, index) => `  commit id: "commit ${index}"`).join('\n')}`
  const sizeOf = svg => svg.match(/viewBox="\S+ \S+ ([\d.]+) ([\d.]+)"/).slice(1).map(Number)

  const [wide, narrow] = [[], ['--columns', '60', '--rows', '60']].map(args => sizeOf(drawD2Svg(source, { args })))

  expect(wide[0]).toBeGreaterThan(wide[1])
  expect(narrow[0]).toBeLessThan(narrow[1])
})
