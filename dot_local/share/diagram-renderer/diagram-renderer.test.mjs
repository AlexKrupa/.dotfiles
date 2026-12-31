// Tests for ~/.local/bin/diagram-renderer. They need `d2`, `mmdc`, and Chrome.
//
// Run: bun test ~/.local/share/diagram-renderer/

import { afterAll, describe, expect, test } from 'bun:test'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, utimesSync, writeFileSync } from 'node:fs'
import { homedir, tmpdir } from 'node:os'
import { join } from 'node:path'

const TOOL = join(homedir(), '.local/bin/diagram-renderer')
const SAMPLES = join(import.meta.dir, 'samples')
const root = mkdtempSync(join(tmpdir(), 'diagram-renderer-'))
const SLOW = 30_000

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
  const samples = { types: true, big: true, seq: true, state: true, class: false, er: false }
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

  test('maps the portable mark colors to the dark palette', () => {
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
    for (const source of [SOURCE, 'classDiagram\n  class Cart\n']) {
      const { width } = pngSize(run([], { stdin: source }).stdout.trim())
      const svgWidth = Number(/<svg[^>]*\swidth="([\d.]+)"/.exec(drawSvg(source))[1])

      expect(Math.abs(width - 2 * svgWidth)).toBeLessThan(6)
    }
  }, SLOW)

  test('rejects an unknown option', () => {
    expect(run(['--bad'])).toMatchObject({ exitCode: 1, stdout: '' })
  })
})
