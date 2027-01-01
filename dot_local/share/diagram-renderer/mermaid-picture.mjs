// Draws the Mermaid source from stdin. Runs in Node, because mermaid-cli needs it.
//
// `mmdc` has no option for a font file, but its module has one. The module also puts the font and
// its license into an SVG.
//
// Usage: node mermaid-picture.mjs <index.js of mermaid-cli> <output> <scale> <id> <background> <type>

import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

const [, , module, output, scale, svgId, backgroundColor, type] = process.argv
const { run } = await import(pathToFileURL(module).href)
const pathOf = name => join(import.meta.dirname, name)
const settings = name => JSON.parse(readFileSync(pathOf(name), 'utf8'))

const FONT_CSS = pathOf('font/source-sans.css')
const WARDLEY_CSS = pathOf('wardley.css')
const isWardley = /^wardley/.test(type)

/** The module puts a font only into an SVG that has a style sheet. */
const addStyleSheet = path => {
  const font = readFileSync(pathOf('font/SourceSans3VF-Upright.ttf.woff2'), 'base64')
  const css = [
    `/* ${readFileSync(pathOf('font/LICENSE.txt'), 'utf8')} */`,
    readFileSync(FONT_CSS, 'utf8').replace(/url\("[^"]*"\)/, `url("data:font/woff2;base64,${font}")`),
    readFileSync(WARDLEY_CSS, 'utf8'),
  ].join('\n').replace(/&/g, '&amp;').replace(/</g, '&lt;')
  writeFileSync(path, readFileSync(path, 'utf8').replace(/<svg[^>]*>/, root => `${root}<style>${css}</style>`))
}

try {
  await run(undefined, output, {
    quiet: true,
    puppeteerConfig: { headless: 'shell', ...settings('puppeteer.json') },
    parseMMDOptions: {
      mermaidConfig: settings('mermaid.json'),
      customFontCSS: [FONT_CSS, ...(isWardley ? [WARDLEY_CSS] : [])].map(path => ({ cssUrl: pathToFileURL(path) })),
      fontEmbed: !isWardley,
      viewport: { width: 0, height: 0, deviceScaleFactor: Number(scale) },
      backgroundColor,
      svgId,
    },
  })
  if (isWardley && output.endsWith('.svg')) addStyleSheet(output)
} catch (error) {
  console.error(error.stack)
  process.exit(1)
}
