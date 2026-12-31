// Tests for ~/.local/bin/diagram-renderer. They need `d2`, `mmdc`, and Chrome.
//
// Run: bun test ~/.local/share/diagram-renderer/

import { afterAll, describe, expect, test } from 'bun:test'
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs'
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
})

describe('sequence diagram', () => {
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

  test('gives one line with the reason when nothing can draw', () => {
    for (const source of [INVALID, 'not a diagram\n', '']) {
      const { exitCode, stdout, stderr } = run([], { stdin: source })

      expect({ exitCode, stdout }).toEqual({ exitCode: 1, stdout: '' })
      expect(stderr).toMatch(/^[^\n]{10,}\n$/)
    }
    expect(run([], { stdin: INVALID }).stderr).toContain('line 2')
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
