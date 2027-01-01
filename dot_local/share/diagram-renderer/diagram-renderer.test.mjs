// Tests for ~/.local/bin/diagram-renderer. They need `d2`, `mmdc`, and Chrome.
//
// Run: bun test ~/.local/share/diagram-renderer/

import { afterAll, describe, expect, test } from 'bun:test'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, statSync, utimesSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { DRACULA, writeTheme } from './fixtures/themes.mjs'

const TOOL = join(import.meta.dir, '../../bin/diagram-renderer')
const SAMPLES = join(import.meta.dir, 'samples')
const root = mkdtempSync(join(tmpdir(), 'diagram-renderer-'))
const SLOW = 30_000

writeTheme(join(root, 'state'), DRACULA)

afterAll(() => rmSync(root, { recursive: true }))

const run = (args, { stdin = '', env = {} } = {}) => {
  const { exitCode, stdout, stderr } = Bun.spawnSync([TOOL, ...args], {
    stdin: Buffer.from(stdin),
    env: { ...process.env, XDG_CACHE_HOME: join(root, 'cache'), XDG_STATE_HOME: join(root, 'state'), ...env },
  })
  return { exitCode, stdout: stdout.toString(), stderr: stderr.toString() }
}

const drawSvg = source => {
  const { exitCode, stdout, stderr } = run(['--format', 'svg'], { stdin: source })
  expect({ exitCode, stderr }).toEqual({ exitCode: 0, stderr: '' })
  return readFileSync(stdout.trim(), 'utf8')
}

const drawD2Svg = source => {
  const svg = drawSvg(source)
  expect(svg.match(/D2 failed[^<]*/)?.[0]).toBeUndefined()
  expect(isFromD2(svg)).toBe(true)
  return svg
}

const isFromD2 = svg => svg.includes('d2-svg')
const pngSize = path => {
  const data = readFileSync(path)
  expect(data.subarray(1, 4).toString()).toBe('PNG')
  return { width: data.readUInt32BE(16), height: data.readUInt32BE(20) }
}
const textPosition = (svg, text) => {
  const [, x, y] = svg.match(new RegExp(`<text x="([\\d.-]+)" y="([\\d.-]+)"[^>]*>${text}<`))
  return { x: Number(x), y: Number(y) }
}

test('keeps a PNG within the limits of Claude Code and herdr', () => {
  // At full scale, some of these pictures are a little larger than a limit.
  const sizes = [[12, 1], [14, 1], [16, 1], [18, 1], [20, 1], [10, 14], [10, 24]]
  for (const [length, rowCount] of sizes) {
    const rows = Array.from({ length: rowCount }, (_, row) =>
      Array.from({ length }, (_, index) => `n${row}_${index}["Box ${index}"]`).join(' -->|"uses"| '))

    const { stdout } = run([], { stdin: `flowchart LR\n  ${rows.join('\n  ')}` })

    const { width, height } = pngSize(stdout.trim())
    expect(Math.max(width, height)).toBeLessThanOrEqual(4096)
    expect(width * height).toBeLessThanOrEqual(4_000_000)
  }
}, SLOW)

describe('pane size', () => {
  const chain = (direction, length) =>
    `flowchart ${direction}\n  ${Array.from({ length }, (_, index) => `n${index}["Box ${index}"]`).join(' --> ')}`
  const sizeIn = (source, ...pane) => pngSize(run(pane, { stdin: source }).stdout.trim())
  const isWide = ({ width, height }) => width > height

  test('turns a diagram that is too wide or too high for the pane', () => {
    expect(isWide(sizeIn(chain('LR', 9), '--columns', '60', '--rows', '60'))).toBe(false)
    expect(isWide(sizeIn(chain('TD', 9), '--columns', '200', '--rows', '20'))).toBe(true)
  })

  test('keeps the direction of a diagram that fits, or without a pane size', () => {
    expect(isWide(sizeIn(chain('LR', 4), '--columns', '100', '--rows', '60'))).toBe(true)
    expect(isWide(sizeIn(chain('LR', 9)))).toBe(true)
  })

  test('puts the legend below a diagram only in a narrow pane', () => {
    const file = join(SAMPLES, 'types.mmd')
    const wide = pngSize(run(['--columns', '400', '--rows', '80', file]).stdout.trim())
    const narrow = pngSize(run(['--columns', '100', '--rows', '60', file]).stdout.trim())

    expect(wide).toEqual(pngSize(run([file]).stdout.trim()))
    expect(narrow.width).toBeLessThan(wide.width * 0.7)
  })

  test('does not lose the D2 picture when D2 is too slow to compare layouts', () => {
    const bin = mkdtempSync(join(root, 'slow-'))
    writeFileSync(join(bin, 'd2'), `#!/bin/sh\nsleep 1.8\nexec ${Bun.which('d2')} "$@"\n`, { mode: 0o755 })
    const source = readFileSync(join(SAMPLES, 'types.mmd'), 'utf8')
    const env = { PATH: `${bin}:${process.env.PATH}` }

    const picture = run(['--format', 'svg', '--columns', '100'], { stdin: source, env }).stdout.trim()

    expect(isFromD2(readFileSync(picture, 'utf8'))).toBe(true)
  }, 20_000)

  test('refuses a pane size that is not a number', () => {
    expect(run(['--columns', 'x'], { stdin: 'flowchart LR\n  a --> b' })).toMatchObject({ exitCode: 1 })
  })
})

describe('samples', () => {
  const samples = { types: true, big: true, seq: true, state: true, class: true, er: true, requirement: true }
  for (const [name, usesD2] of Object.entries(samples)) {
    test(`draws ${name} with ${usesD2 ? 'D2' : 'Mermaid'}`, () => {
      const file = join(SAMPLES, `${name}.mmd`)

      const png = run([file])
      const svg = drawSvg(readFileSync(file, 'utf8'))

      expect(png).toMatchObject({ exitCode: 0, stderr: '' })
      expect(pngSize(png.stdout.trim()).width).toBeGreaterThan(300)
      expect(statSync(png.stdout.trim()).size).toBeLessThan(2 * 1024 * 1024)
      expect(isFromD2(svg)).toBe(usesD2)
      expect(svg).not.toContain('D2 failed')
    }, SLOW)
  }
})

describe('flowchart', () => {
  test('puts the legend at the bottom right', () => {
    const svg = drawSvg(readFileSync(join(SAMPLES, 'types.mmd'), 'utf8'))

    const legend = textPosition(svg, 'Legend')
    const lastBox = textPosition(svg, '\\+ Money')
    const lowestBox = textPosition(svg, '- LegacyBiller')

    expect(legend.x).toBeGreaterThan(lastBox.x)
    expect(legend.y).toBeGreaterThan(lowestBox.y)
  })

  test('replaces the portable mark colors with the colors of the theme', () => {
    const svg = drawSvg(`flowchart LR
      a["+ A"]:::added --> b["- B"]:::removed --> c["C"]:::changed --> d["D"]:::affected
      classDef added stroke:#2da44e,stroke-width:2px
      classDef removed stroke:#cf222e,stroke-width:2px
      classDef changed stroke:#d4a72c,stroke-width:2px
      classDef affected stroke:#e16f24,stroke-width:2px,stroke-dasharray:4`)

    for (const color of ['#50fa7b', '#ff5555', '#f1fa8c', '#ffb86c']) expect(svg).toContain(color)
    for (const color of ['#2da44e', '#cf222e', '#d4a72c', '#e16f24']) expect(svg).not.toContain(color)
  })

  test('colors the links that linkStyle selects', () => {
    const svg = drawD2Svg(`flowchart LR
      a & b --> c
      c ~~~ d
      c --> d --> e
      linkStyle 1 stroke:#2da44e
      linkStyle 4 stroke:#cf222e`)

    const colors = [...svg.matchAll(/<path [^>]*stroke="([^"]*)"[^>]*class="connection/g)].map(([, color]) => color)
    const normal = colors[0]
    expect(colors).toEqual([normal, '#50fa7b', normal, normal, '#ff5555'])
  })

  test('draws two subgraphs that mention each other', () => {
    const svg = drawD2Svg(`flowchart LR
      subgraph A
        a --> B
      end
      subgraph B
        b --> A
      end`)

    expect(svg).toContain('>a<')
    expect(svg).toContain('>b<')
    expect(svg).not.toContain('undefined')
  })

  test('ignores directives and comments with quotes', () => {
    const svg = drawD2Svg(`%%{init: {
        "theme": "dark"
      }}%%
      flowchart LR
        %% the 5" pipe
        first --> second`)

    expect(svg).toContain('>first<')
    expect(svg).toContain('>second<')
  })

  test('keeps the text of every shape, link, and nested subgraph', () => {
    const svg = drawSvg(`---
title: Whole picture
---
      graph TD;
      %% a comment
      subgraph outer [Outer frame]
        subgraph inner["Inner frame"]
          a[Square] --> b(Rounded) & c([Stadium])
        end
        d[(Store)]
      end
      b -- text in link --> e{Choice?}
      c -. dotted text .-> f{{Hexagon}}
      e ==>|thick| g((Circle)) <--> h[[Sub]]
      f --x i[/Slanted/]; i --- j["#quot;Quoted#quot; \${x} &lt;T&gt;<br/>line 2"]
      j --> j
      a ~~~ d
      inner --> h
      style a fill:#ffffff
      click a "https://example.com"`)

    expect(isFromD2(svg)).toBe(true)
    for (const text of ['Whole picture', 'Outer frame', 'Inner frame', 'Square', 'Rounded', 'Stadium', 'Store',
      'text in link', 'Choice\\?', 'dotted text', 'Hexagon', 'thick', 'Circle', 'Sub', 'Slanted',
      '(&#34;|&quot;|")Quoted(&#34;|&quot;|") \\$\\{x\\} &lt;T&gt;', 'line 2']) expect(svg).toMatch(new RegExp(`>${text}<`))
  })
})

describe('state diagram', () => {
  test('keeps composite states, notes, choices, and class colors', () => {
    const svg = drawSvg(`stateDiagram-v2
      direction LR
      [*] --> Active
      state "Active state" as Active {
        [*] --> Idle
        Idle --> Busy : work
      }
      state check <<choice>>
      Active --> check
      check --> Failed:::added : no
      Failed : Has failed
      note right of Failed : Look here
      Failed --> [*]
      classDef added stroke:#2da44e`)

    expect(isFromD2(svg)).toBe(true)
    for (const text of ['Active state', 'Idle', 'Busy', 'work', 'Has failed', 'Look here', '#50fa7b']) expect(svg).toContain(text)
  })

  test('uses the description of a composite state as its title', () => {
    const svg = drawD2Svg(`stateDiagram-v2
      state "Payment in progress" as Paying
      state Paying {
        Sent --> Received
      }`)

    expect(svg).toContain('>Payment in progress<')
    expect(svg).not.toContain('>Paying<')
  })
})

describe('sequence diagram', () => {
  test('keeps the messages after an unpaired quote, and a color in a message', () => {
    const svg = drawD2Svg(`sequenceDiagram
      A->>B: open the 5" file with #2da44e
      B->>C: read`)

    expect(svg).toMatch(/>open the 5(&#34;|&quot;|") file with #2da44e</)
    expect(svg).toContain('>read<')
  })

  test('keeps notes, frames, activations, and every arrow', () => {
    const svg = drawSvg(`sequenceDiagram
      autonumber
      actor U as User
      participant A as + App
      U->>+A: start
      A->>A: think
      Note over U,A: shared note
      alt is ok
        A-->>-U: done
      else has failed
        A--xU: - broken
      end
      loop every 5s
        U-)A: ping
        activate A
        A-->U: pong
        deactivate A
      end
      Note right of A: last note`)

    expect(isFromD2(svg)).toBe(true)
    for (const text of ['User', '+ App', 'start', 'think', 'shared note', 'is ok', 'has failed', '- broken',
      'every 5s', 'ping', 'pong', 'last note', '#50fa7b', '#ff5555']) expect(svg).toContain(text)
  })
})

describe('tables', () => {
  const ENTITIES = { '&lt;': '<', '&gt;': '>', '&amp;': '&' }
  const plain = text => text.replace(/&\w+;/g, entity => ENTITIES[entity]).replace(/\u200b/g, '')
  /** The texts of each row, from left to right. */
  const rowsOf = svg => {
    const texts = [...svg.matchAll(/<text x="([\d.-]+)" y="([\d.-]+)"[^>]*>([^<]*)<\/text>/g)]
      .map(([, x, y, text]) => ({ x: Number(x), y, text: plain(text) })).filter(({ text }) => text)
    return [...Map.groupBy(texts, ({ y }) => y).values()]
      .map(row => row.toSorted((left, right) => left.x - right.x).map(({ text }) => text))
  }
  /** The line with this label, and its markers as `<number of points> <fill>`. */
  const lineOf = (svg, label) => {
    const path = svg.slice(0, svg.indexOf(`>${label}<`)).match(/<path [^>]*class="connection[^>]*>/g).at(-1)
    const markerOf = side => {
      const id = path.match(new RegExp(`marker-${side}="url\\(#([^)]*)`))?.[1]
      if (!id) return null
      const marker = svg.match(new RegExp(`<marker id="${id}".*?</marker>`, 's'))[0]
      const [, points, rest] = marker.match(/<polygon points="([^"]*)"([^>]*)/)
      return `${points.trim().split(/\s+/).length} ${rest.includes('fill="none"') ? 'hollow' : 'filled'}`
    }
    return {
      color: path.match(/stroke="([^"]*)"/)[1],
      isDashed: path.includes('stroke-dasharray'),
      start: markerOf('start'),
      end: markerOf('end'),
    }
  }

  test('keeps the text of class members and splits it into name, type, and marker', () => {
    const rows = rowsOf(drawD2Svg(`classDiagram
      class Gateway~T~ {
        <<sealed interface>>
        +suspend charge(money: Money) Receipt
        +override val name: String
        -HttpClient client
        +create()$ Foo
        +run()*
        #onClick(callback: (Int) -> Unit): Map~String, List~T~~
        ~std::string path
        @get:Rule val rule: TestRule
      }`))

    expect(rows).toEqual([
      ['Gateway<T> «sealed interface»'],
      ['+ suspend charge(money: Money)', 'Receipt'],
      ['+ override val name', 'String'],
      ['- HttpClient client'],
      ['+ create()', 'Foo', 'static'],
      ['+ run()', 'abstract'],
      ['# onClick(callback: (Int) -> Unit)', 'Map<String, List<T>>'],
      ['~ std::string path'],
      ['@get:Rule val rule', 'TestRule'],
    ])
  })

  test('keeps equal members, and names that differ only in case or are words of D2', () => {
    const rows = rowsOf(drawD2Svg(`classDiagram
      class Cart {
        get(x) A
        get(x) B
        GET(x) C
        label
        shape: Int
      }`))

    expect(rows.slice(1)).toEqual([['get(x)', 'A'], ['get(x)', 'B'], ['GET(x)', 'C'], ['label'], ['shape', 'Int']])
  })

  test('shows the columns of an entity with the keys and the comment', () => {
    const rows = rowsOf(drawD2Svg(`erDiagram
      p[Person] {
        int id PK, FK "the buyer"
        string email "unique"
        List~String~ tags
      }`))

    expect(rows).toEqual([
      ['Person'], ['id', 'int', 'PK, FK - the buyer'], ['email', 'string', 'unique'], ['tags', 'List<String>'],
    ])
  })

  test('shows all fields of a requirement, and a long text in several rows', () => {
    const rows = rowsOf(drawD2Svg(readFileSync(join(SAMPLES, 'requirement.mmd'), 'utf8')))

    for (const row of [
      ['pay_once «Functional Requirement»'], ['ID', 'PAY-1'],
      ['Text', 'A customer pays once for each order, also if the'], ['app restarts during the payment'],
      ['Risk', 'High'], ['Verification', 'Test'], ['«contains»'],
    ]) expect(rows).toContainEqual(row)
    for (const text of ['Doc Ref', 'docs/payments.md', '«satisfies»']) expect(rows.flat()).toContain(text)
  })

  test('draws the UML marker of each relation, the cardinalities, and the colors of marked lines', () => {
    const svg = drawD2Svg(`classDiagram
      A <|.. B : "+ implements"
      C "1" *-- "0..*" D : - has
      E o-- F : collects
      G --> H : calls
      I ..> J : needs
      K -- L : knows`)

    const normal = lineOf(svg, 'calls').color
    expect(lineOf(svg, '+ implements')).toEqual({ color: '#50fa7b', isDashed: true, start: '3 hollow', end: null })
    expect(lineOf(svg, '- has')).toEqual({ color: '#ff5555', isDashed: false, start: '4 filled', end: null })
    expect(lineOf(svg, 'collects')).toEqual({ color: normal, isDashed: false, start: '4 hollow', end: null })
    expect(lineOf(svg, 'calls')).toEqual({ color: normal, isDashed: false, start: null, end: '4 filled' })
    expect(lineOf(svg, 'needs')).toEqual({ color: normal, isDashed: true, start: null, end: '4 filled' })
    expect(lineOf(svg, 'knows')).toEqual({ color: normal, isDashed: false, start: null, end: null })
    for (const text of ['1', '0..*']) expect(svg).toContain(`>${text}<`)
  })

  test('connects tables at their sides if the direction is horizontal', () => {
    const connection = direction => {
      const svg = drawD2Svg(`classDiagram
        direction ${direction}
        class Cart { +items: List }
        class Shop { +name: String }
        Cart --> Shop : uses`)
      const [, path] = svg.match(/<path d="([^"]*)"[^>]*class="connection/)
      const points = path.match(/-?[\d.]+ -?[\d.]+/g).map(point => point.split(' ').map(Number))
      const isHorizontal = ([from, to]) => Math.abs(from[1] - to[1]) < 1
      return { start: isHorizontal(points.slice(0, 2)), end: isHorizontal(points.slice(-2)), goesRight: points.at(-1)[0] > points[0][0] }
    }

    expect(connection('LR')).toEqual({ start: true, end: true, goesRight: true })
    expect(connection('RL')).toEqual({ start: true, end: true, goesRight: false })
    expect(connection('TB')).toMatchObject({ start: false, end: false })
  })

  test('draws tables with ELK if TALA fails', () => {
    const bin = mkdtempSync(join(root, 'tala-'))
    writeFileSync(join(bin, 'd2'), `#!/bin/sh\ncase "$*" in *tala*) exit 1;; esac\nexec ${Bun.which('d2')} "$@"\n`, { mode: 0o755 })
    const env = { PATH: `${bin}:${process.env.PATH}` }

    const picture = run(['--format', 'svg'], { stdin: 'classDiagram\n  Left --> Right\n', env }).stdout.trim()

    const svg = readFileSync(picture, 'utf8')
    expect(isFromD2(svg)).toBe(true)
    expect(svg).not.toContain('D2 failed')
  })

  test('draws crow feet at both ends of an ER line', () => {
    const svg = drawD2Svg(`erDiagram
      A ||--o{ B : "+ has"
      B }|..o| C : may`)

    const markers = svg.match(/marker-(start|end)="/g)
    expect(markers).toHaveLength(4)
    expect(new Set(svg.match(/<marker id="[^"]*"/g)).size).toBe(4)
  })

  test('draws notes, nested namespaces, and ER subgraphs', () => {
    const classes = drawD2Svg(`classDiagram
      note "Free note"
      namespace core.pay {
        class Cart["The cart"]
      }
      note for Cart "Look<br/>here"`)
    const entities = drawD2Svg(`erDiagram
      subgraph outer [The shop]
        subgraph inner [The stock]
          ITEM
        end
      end
      outer ||--o{ LOG : writes`)

    for (const text of ['Free note', 'core', 'pay', 'The cart', 'Look', 'here']) expect(classes).toContain(`>${text}<`)
    for (const text of ['The shop', 'The stock', 'ITEM', 'LOG', 'writes']) expect(entities).toContain(`>${text}<`)
  })

  test('colors the header and the border, and keeps the header readable', () => {
    const headerOf = (svg, name) => {
      const before = svg.slice(0, svg.indexOf(`>${name}<`))
      return {
        fill: before.match(/<rect [^>]*class="class_header[^>]*/g).at(-1).match(/fill="([^"]*)"/)[1],
        text: before.slice(before.lastIndexOf('<text ')).match(/fill="([^"]*)"/)[1],
      }
    }
    const svg = drawD2Svg(`classDiagram
      class Added:::added
      class Affected
      class White
      class Plain
      class Dark
      class Affected:::affected
      classDef added stroke:#2da44e,stroke-width:2px
      classDef affected stroke:#e16f24,stroke-dasharray:6 4
      style White fill:white,stroke:#333,color:#eee
      style Dark fill:#111`)

    const normal = { fill: '#515c83', text: '#f8f8f2' }
    expect(headerOf(svg, 'Added')).toEqual({ fill: '#50fa7b', text: '#282a36' })
    expect(headerOf(svg, 'Affected')).toEqual({ fill: '#ffb86c', text: '#282a36' })
    expect(headerOf(svg, 'White')).toEqual({ fill: '#ffffff', text: '#282a36' })
    expect(headerOf(svg, 'Plain')).toEqual(normal)
    expect(headerOf(svg, 'Dark')).toEqual(normal)
    expect(svg.match(/stroke-dasharray/g)).toHaveLength(1)
  })
})

describe('failures', () => {
  const OUTSIDE_D2 = 'flowchart LR\n  a@{ shape: delay, label: "Wait" } --> b["B"]\n'
  const INVALID = 'flowchart LR\n  a --> --> b\n'

  test('draws with Mermaid and shows the reason when D2 cannot draw', () => {
    const svg = drawSvg(OUTSIDE_D2)
    const png = run([], { stdin: OUTSIDE_D2 })

    expect(isFromD2(svg)).toBe(false)
    expect(svg).toContain('Wait')
    expect(svg).toMatch(/D2 failed: .*line 2.*@\{ shape: delay/)
    expect(png).toMatchObject({ exitCode: 0, stderr: '' })
    expect(readFileSync(join(root, 'state/diagram-renderer/log'), 'utf8')).toContain('D2 failed: ')
  }, SLOW)

  test('leaves source to Mermaid that D2 would draw wrong', () => {
    const sources = {
      'several statements': 'sequenceDiagram\n  A->>B: hello; B->>C: bye\n',
      'numbers start': 'sequenceDiagram\n  A->>B: one\n  autonumber\n  B->>A: two\n',
      'a2 is in A and in B': 'stateDiagram-v2\n  state A {\n a1 --> a2\n }\n  state B {\n a2 --> b1\n }\n',
      '& needs a space': 'flowchart LR\n  a&b --> c\n',
    }
    for (const source of Object.values(sources)) expect(drawSvg(source)).toContain('D2 failed: cannot translate line')
    const log = readFileSync(join(root, 'state/diagram-renderer/log'), 'utf8')
    for (const reason of Object.keys(sources)) expect(log).toContain(reason)
  }, SLOW)

  test('leaves parts of parsed diagrams to Mermaid that the tables cannot show', () => {
    const sources = {
      'lollipop interface': 'classDiagram\n  Api ()-- Shop\n',
      'different type parameters': 'classDiagram\n  A~T~ --> B\n  A~U~ --> C\n',
      'reads only the direction': 'classDiagram\n  A --> B : direction LR\n',
      'formatted text': 'erDiagram\n  A["<b>x</b>"]\n',
      'two elements with the name r': 'requirementDiagram\n  element r {\n type: a\n }\n  element r {\n type: b\n }\n',
    }
    for (const source of Object.values(sources)) expect(drawSvg(source)).toContain('D2 failed: ')
    const log = readFileSync(join(root, 'state/diagram-renderer/log'), 'utf8')
    for (const reason of Object.keys(sources)) expect(log).toContain(reason)
  }, SLOW)

  test('draws with Mermaid after an unexpected error in a translator', () => {
    const svg = drawSvg('flowchart LR\n  a["#9999999999;"] --> b\n')

    expect(isFromD2(svg)).toBe(false)
    expect(svg).toContain('D2 failed: ')
  }, SLOW)

  test('draws with Mermaid when its parsers cannot be loaded', () => {
    const bin = mkdtempSync(join(root, 'mmdc-'))
    const cli = join(dirname(realpathSync(Bun.which('mmdc'))), 'index.js')
    writeFileSync(join(bin, 'mmdc'), '', { mode: 0o755 })
    writeFileSync(join(bin, 'index.js'), `export * from '${cli}'\n`)
    writeFileSync(join(bin, 'package.json'), '{ "type": "module" }')
    const env = { PATH: `${bin}:${process.env.PATH}` }

    const picture = run(['--format', 'svg'], { stdin: 'classDiagram\n  class Lonely\n', env }).stdout.trim()

    const svg = readFileSync(picture, 'utf8')
    expect(isFromD2(svg)).toBe(false)
    expect(svg).toContain('Lonely')
    expect(svg).toContain('cannot load the parsers of Mermaid')
  }, SLOW)

  test('gives one line with the reason when nothing can draw', () => {
    for (const source of [INVALID, 'not a diagram\n', '']) {
      const { exitCode, stdout, stderr } = run([], { stdin: source })

      expect({ exitCode, stdout }).toEqual({ exitCode: 1, stdout: '' })
      expect(stderr).toMatch(/^[^\n]{10,}\n$/)
    }
    expect(run([], { stdin: INVALID }).stderr).toContain('line 2')
  }, SLOW)

  test('tries D2 again some time after it stopped', () => {
    const bin = join(root, 'bin')
    mkdirSync(bin)
    writeFileSync(join(bin, 'd2'), '#!/bin/sh\necho broken >&2; exit 1\n', { mode: 0o755 })
    const source = 'flowchart LR\n  before --> after\n'
    const env = { PATH: `${bin}:${process.env.PATH}` }

    const first = run(['--format', 'svg'], { stdin: source, env }).stdout.trim()
    const isFirstFromD2 = isFromD2(readFileSync(first, 'utf8'))
    utimesSync(first, 0, (Date.now() - 11 * 60 * 1000) / 1000)
    writeFileSync(join(bin, 'd2'), `#!/bin/sh\nexec ${Bun.which('d2')} "$@"\n`)
    const second = run(['--format', 'svg'], { stdin: source, env }).stdout.trim()

    expect(isFirstFromD2).toBe(false)
    expect(isFromD2(readFileSync(second, 'utf8'))).toBe(true)
  }, SLOW)

  test('gives a picture for a diagram without nodes', () => {
    expect(run([], { stdin: 'flowchart LR\n' })).toMatchObject({ exitCode: 0, stderr: '' })
  }, SLOW)

  test('names a missing input file', () => {
    const { exitCode, stderr } = run(['/nonexistent.mmd'])

    expect(exitCode).toBe(1)
    expect(stderr).toMatch(/^[^\n]*\/nonexistent\.mmd[^\n]*\n$/)
  })
})

describe('output', () => {
  const SOURCE = 'flowchart LR\n  one --> two\n'

  test('uses the cached picture on the second call', () => {
    const first = run([], { stdin: SOURCE }).stdout.trim()
    const { mtimeMs } = statSync(first)

    const second = run([], { stdin: SOURCE }).stdout.trim()

    expect(second).toBe(first)
    expect(statSync(second).mtimeMs).toBe(mtimeMs)
  })

  test('draws at the same time as other calls that clean the cache', async () => {
    const cache = join(root, 'shared-cache')
    mkdirSync(join(cache, 'diagram-renderer'), { recursive: true })
    for (let round = 0; round < 5; round++) {
      for (let index = 0; index < 200; index++) {
        const old = join(cache, 'diagram-renderer', `old${index}.png`)
        writeFileSync(old, '')
        utimesSync(old, 0, 0)
      }
      const calls = Array.from({ length: 4 }, (_, index) => Bun.spawn([TOOL], {
        stdin: Buffer.from(`flowchart LR\n  r${round} --> i${index}\n`),
        env: { ...process.env, XDG_CACHE_HOME: cache, XDG_STATE_HOME: join(root, 'state') },
        stderr: 'pipe',
      }))
      const errors = await Promise.all(calls.map(call => new Response(call.stderr).text()))
      expect(errors).toEqual(['', '', '', ''])
    }
  }, SLOW)

  test('loads nothing from the network', async () => {
    const requests = []
    using server = Bun.serve({ port: 0, fetch: request => (requests.push(request.url), new Response('')) })
    const image = host => `<img src='http://${host}:${server.port}/${host}'>`
    const source = `flowchart LR\n  a["${image('127.0.0.1')}${image('localhost')}text"] --> b\n`

    const call = Bun.spawn([TOOL], {
      stdin: Buffer.from(source),
      env: { ...process.env, XDG_CACHE_HOME: join(root, 'cache'), XDG_STATE_HOME: join(root, 'state') },
      stdout: 'ignore',
    })

    expect(await call.exited).toBe(0)
    expect(requests).toEqual([])
  }, SLOW)

  test('writes to the given file and prints nothing', () => {
    const output = join(root, 'picture.svg')

    const result = run(['--format', 'svg', '--output', output], { stdin: SOURCE })

    expect(result).toEqual({ exitCode: 0, stdout: '', stderr: '' })
    expect(existsSync(output)).toBe(true)
    expect(readFileSync(output, 'utf8')).toStartWith('<svg')
  })

  test('gives a PNG two pixels for each SVG pixel, from both tools', () => {
    for (const source of [SOURCE, 'pie\n  "Cart" : 1\n']) {
      const { width } = pngSize(run([], { stdin: source }).stdout.trim())
      const svgWidth = Number(/<svg[^>]*\swidth="([\d.]+)"/.exec(drawSvg(source))[1])

      expect(Math.abs(width - 2 * svgWidth)).toBeLessThan(6)
    }
  }, SLOW)

  test('rejects an unknown option', () => {
    expect(run(['--bad'])).toMatchObject({ exitCode: 1, stdout: '' })
  })
})
