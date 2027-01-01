// Tests for the C4, swimlane, agent flow, use case, tree, and railroad diagrams of
// ~/.local/bin/diagram-renderer. They need `d2` and `mmdc`, and Chrome for the fallback.
//
// Run: bun test ~/.local/share/diagram-renderer/trees-and-graphs.test.mjs

import { afterAll, describe, expect, test } from 'bun:test'
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { DRACULA, writeTheme } from './fixtures/themes.mjs'

const TOOL = join(import.meta.dir, '../../bin/diagram-renderer')
const SAMPLES = join(import.meta.dir, 'samples')
const { green: ADDED, red: REMOVED } = DRACULA.palette
const root = mkdtempSync(join(tmpdir(), 'diagram-renderer-'))

writeTheme(join(root, 'state'), DRACULA)

afterAll(() => rmSync(root, { recursive: true }))

const drawSvg = source => {
  const { exitCode, stdout, stderr } = Bun.spawnSync([TOOL, '--format', 'svg'], {
    stdin: Buffer.from(source),
    env: { ...process.env, XDG_CACHE_HOME: join(root, 'cache'), XDG_STATE_HOME: join(root, 'state') },
  })
  expect({ exitCode, stderr: stderr.toString() }).toEqual({ exitCode: 0, stderr: '' })
  return readFileSync(stdout.toString().trim(), 'utf8')
}

const isFromD2 = svg => svg.includes('d2-svg')

const drawD2Svg = source => {
  const svg = drawSvg(source)
  expect(svg.match(/D2 failed[^<]*/)?.[0]).toBeUndefined()
  expect(isFromD2(svg)).toBe(true)
  return svg
}

const unescape = text =>
  text.replace(/&#(\d+);/g, (_, code) => String.fromCodePoint(Number(code)))
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&amp;/g, '&')

/** The texts of a picture with their positions. A text with several lines gives one item for each line. */
const textsOf = svg =>
  [...svg.matchAll(/<text x="([\d.-]+)" y="([\d.-]+)"[^>]*>(.*?)<\/text>/gs)].flatMap(([, x, y, content]) => {
    const lines = [...content.matchAll(/<tspan[^>]*>(.*?)<\/tspan>/gs)].map(([, line]) => line)
    return (lines.length ? lines : [content]).map(line => ({ x: Number(x), y: Number(y), text: unescape(line).replace(/\u00a0/g, ' ') }))
  })

const textNames = svg => textsOf(svg).map(({ text }) => text)

const positionsIn = svg => {
  const texts = textsOf(svg)
  return name => texts.find(({ text }) => text === name) ?? expect.unreachable(`no text ${name}`)
}

const strokesOf = svg => [...svg.matchAll(/<path [^>]*stroke="([^"]*)"[^>]*class="connection/g)].map(([, color]) => color)

describe('samples', () => {
  for (const name of ['c4', 'swimlane', 'agentflow', 'usecase', 'mindmap', 'ishikawa', 'treeview', 'railroad']) {
    test(`draws ${name} with D2`, () => {
      drawD2Svg(readFileSync(join(SAMPLES, `${name}.mmd`), 'utf8'))
    })
  }
})

describe('C4', () => {
  test('shows the name, the type, the technology, and the description of each element', () => {
    const texts = textNames(drawD2Svg(`C4Container
      title The shop
      Person_Ext(user, "User", "Buys things")
      System_Boundary(shop, "Shop") {
        ContainerDb(db, "Orders", "PostgreSQL", "All orders")
      }
      Rel(user, db, "reads", "SQL")`))

    for (const text of [
      'The shop', 'User', '[External Person]', 'Buys things', 'Shop [System]',
      'Orders', '[Container: PostgreSQL]', 'All orders', 'reads', '[SQL]',
    ]) expect(texts).toContain(text)
  })

  test('draws every header', () => {
    for (const header of ['C4Context', 'C4Component', 'C4Deployment']) {
      expect(textNames(drawD2Svg(`${header}\n  System(a, "Shop")`))).toContain('Shop')
    }
  })

  test('numbers the lines of a dynamic diagram and keeps two lines between the same elements', () => {
    const texts = textNames(drawD2Svg(`C4Dynamic
      System(a, "A")
      System(b, "B")
      Rel(a, b, "first")
      Rel(a, b, "second")`))

    expect(texts).toContain('1: first')
    expect(texts).toContain('2: second')
  })

  test('shows the description of a deployment node', () => {
    const texts = textNames(drawD2Svg(`C4Deployment
      Deployment_Node(server, "Server", "Ubuntu", "Two machines") {
        Container(api, "API", "Kotlin")
      }`))

    expect(texts).toContain('Server [Ubuntu] - Two machines')
  })

  test('prefers the title of the diagram to the one of the frontmatter', () => {
    const texts = textNames(drawD2Svg('---\ntitle: Outer\n---\nC4Context\n  title Inner\n  System(a, "A")'))

    expect(texts).toContain('Inner')
    expect(texts).not.toContain('Outer')
  })

  test('applies the colors of elements and lines', () => {
    const svg = drawD2Svg(`C4Context
      System(a, "A")
      System(b, "B")
      Rel(a, b, "calls")
      Rel(b, a, "- answers")
      UpdateElementStyle(a, $bgColor="navy", $borderColor="#ffb86c")
      UpdateRelStyle(a, b, $textColor="#f1fa8c", $lineColor="#8be9fd")`)

    for (const color of ['#000080', '#ffb86c', '#f1fa8c']) expect(svg).toContain(color)
    expect(strokesOf(svg)).toEqual(['#8be9fd', REMOVED])
  })

  test('leaves a repeated alias to Mermaid, which keeps only the last element', () => {
    const svg = drawSvg('C4Context\n  System(a, "First")\n  System(a, "Second")')

    expect(isFromD2(svg)).toBe(false)
    expect(svg).toContain('two elements with the alias a')
  }, 30_000)
})

describe('swimlanes', () => {
  const lanes = direction => `swimlane-beta ${direction}
    subgraph one["Team one"]
      a["Start"]
      d["End"]
    end
    subgraph two["Team two"]
      b["Check"]
    end
    a --> b -->|"+ done"| d
    b -.-> a`

  test('puts the lanes next to each other and the steps in the order of the flow', () => {
    const inRows = positionsIn(drawD2Svg(lanes('LR')))
    const inColumns = positionsIn(drawD2Svg(lanes('TB')))

    expect(inRows('Team one').x).toBe(inRows('Team two').x)
    expect(inRows('Start').x).toBeLessThan(inRows('Check').x)
    expect(inRows('Check').x).toBeLessThan(inRows('End').x)
    expect(inRows('Start').y).toBe(inRows('End').y)
    expect(inColumns('Team one').y).toBe(inColumns('Team two').y)
    expect(inColumns('Start').y).toBeLessThan(inColumns('Check').y)
    expect(inColumns('Check').y).toBeLessThan(inColumns('End').y)
  })

  test('turns the flow around for RL', () => {
    const at = positionsIn(drawD2Svg(lanes('RL')))

    expect(at('Start').x).toBeGreaterThan(at('End').x)
  })

  test('colors a marked line', () => {
    expect(strokesOf(drawD2Svg(lanes('LR')))[1]).toBe(ADDED)
  })

  test('keeps frames in lanes, lines to lanes, and nodes outside lanes', () => {
    const nested = textNames(drawD2Svg(`swimlane-beta LR
      subgraph one["Team one"]
        subgraph inner["Inner"]
          a["A"]
        end
      end
      a --> one`))
    const outside = textNames(drawD2Svg(`${lanes('LR')}\n    d --> e["Outside"]`))

    for (const text of ['Team one', 'Inner', 'A']) expect(nested).toContain(text)
    expect(outside).toContain('Outside')
  })

  test('leaves a line of which Mermaid reads only the direction to Mermaid', () => {
    const svg = drawSvg('swimlane-beta LR\n  subgraph one\n    a["Change direction LR now"]\n    b\n  end')

    expect(svg).toContain('D2 failed')
  }, 30_000)
})

describe('agent flow', () => {
  test('draws flows, connectors, and each kind of node', () => {
    const texts = textNames(drawD2Svg(`agentflow-beta LR
      flow main["Main flow"]
        input@{ shape: input, label: "Ticket" }
        task["Write"]
        tool[["Run"]]
        check{"Good?"}
        act@{ shape: action, label: "Publish" }
      end
      doc@{ shape: refdoc, label: "Rules" }
      connector hub["GitHub"]
      input --> task --> tool --> check -->|"yes"| act
      doc -.- task
      act --x hub`))

    for (const text of ['Main flow', 'Ticket', 'Write', 'Run', 'Good?', 'Publish', 'Rules', 'GitHub', 'yes']) {
      expect(texts).toContain(text)
    }
  })
})

describe('use cases', () => {
  test('draws people, cases, boundaries, notes, tables, and relations', () => {
    const svg = drawD2Svg(`usecase-beta
      actor Buyer <<customer>>
      systemBoundary shop("The shop")
        buy("Buy")
        pay("Pay")
      end
      json config@ {"limit": 5}
      Buyer -- "- pays" --> buy
      buy ..> : include pay
      buy --> config
      note for buy "Needs an account"`)
    const texts = textNames(svg)

    for (const text of ['«customer»', 'Buyer', 'The shop', 'Buy', 'Pay', '«include»', 'config', 'limit', '5', 'Needs an account']) {
      expect(texts).toContain(text)
    }
    expect(strokesOf(svg)).toContain(REMOVED)
  })
})

describe('mind map', () => {
  test('has branches on both sides of the root', () => {
    const at = positionsIn(drawD2Svg(`mindmap
      root((Topic))
        First
          Leaf
        Second
          Other leaf`))

    expect(at('Leaf').x).toBeGreaterThan(at('First').x)
    expect(at('First').x).toBeGreaterThan(at('Topic').x)
    expect(at('Second').x).toBeLessThan(at('Topic').x)
    expect(at('Other leaf').x).toBeLessThan(at('Second').x)
  })

  test('colors the line to a marked topic', () => {
    const svg = drawD2Svg('mindmap\n  root\n    + New\n    - Old')

    expect(strokesOf(svg).sort()).toEqual([ADDED, REMOVED])
  })

  test('shows the name of an icon', () => {
    expect(textNames(drawD2Svg('mindmap\n  root\n    Books\n    ::icon(fa fa-book)'))).toContain('(fa fa-book)')
  })

  test('leaves formatted text to Mermaid', () => {
    expect(isFromD2(drawSvg('mindmap\n  root\n    a *new* topic'))).toBe(false)
  }, 30_000)
})

describe('Ishikawa', () => {
  test('puts the problem after its causes', () => {
    for (const header of ['ishikawa-beta', 'ishikawa']) {
      const at = positionsIn(drawD2Svg(`${header}\n  Problem\n    Cause\n      Detail`))

      expect(at('Detail').x).toBeLessThan(at('Cause').x)
      expect(at('Cause').x).toBeLessThan(at('Problem').x)
    }
  })
})

describe('tree view', () => {
  test('has one row for each file, with guides and descriptions', () => {
    const svg = drawD2Svg(`treeView-beta
      src/
          lib/
              util.js ## helpers
          "+ main.js"`)
    const at = positionsIn(svg)

    const rows = ['src/', '├── lib/', '│   └── util.js', '└── + main.js'].map(at)
    expect(rows.map(({ y }) => y)).toEqual(rows.map(({ y }) => y).sort((left, right) => left - right))
    expect(at('helpers').y).toBe(at('│   └── util.js').y)
    expect(svg).toContain(ADDED)
  })
})

test('tree view: a file shows the name of its icon', () => {
  const texts = textNames(drawD2Svg('treeView-beta\n  a.js icon(logos:js)\n  b.js icon(none)'))

  expect(texts).toEqual(['a.js (logos:js)', 'b.js'])
})

describe('railroad', () => {
  test('draws each rule from left to right', () => {
    const at = positionsIn(drawD2Svg(`railroad-ebnf-beta
      pair = key , "=" , value ;
      key = letter , { letter | " " } ;`))

    expect(at('key').x).toBeLessThan(at('=').x)
    expect(at('=').x).toBeLessThan(at('value').x)
    expect(at('pair').y).toBeLessThan(at('" "').y)
  })

  test('numbers the alternatives of a PEG rule, which are tried in order', () => {
    const at = positionsIn(drawD2Svg('railroad-peg-beta\n  rule <- first / second / third+ ;'))

    for (const [number, name] of [['1', 'first'], ['2', 'second'], ['3', 'third']]) {
      expect(at(number).x).toBeLessThan(at(name).x)
    }
    expect(Math.abs(at('2').y - at('second').y)).toBeLessThan(10)
  })

  test('draws the other three grammars', () => {
    const abnf = textNames(drawD2Svg('railroad-abnf-beta\n  code = 2*4digit "-" *3letter ;'))
    const peg = textNames(drawD2Svg('railroad-peg-beta\n  term <- !"x" factor+ / . ;'))
    const plain = textNames(drawD2Svg('railroad-beta\n  name = sequence(nonterminal("first"), optional(terminal("x"))) ;'))

    for (const text of ['code', 'digit', '2 to 4 times', '-', 'letter', 'at most 3 times']) expect(abnf).toContain(text)
    for (const text of ['term', '!"x"', 'factor', '.']) expect(peg).toContain(text)
    for (const text of ['name', 'first', 'x']) expect(plain).toContain(text)
  })
})
