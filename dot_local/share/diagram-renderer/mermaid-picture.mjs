// Draws the Mermaid source from stdin. Runs in Node, because mermaid-cli needs it.
//
// `mmdc` has no option for a font file, but its module has one. The module also puts the font and
// its license into an SVG.
//
// Usage: node mermaid-picture.mjs <index.js of mermaid-cli> <output> <scale> <id> <background> <type>
//          <settings of Mermaid> <style sheet for Wardley maps>

import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

const [, , module, output, scale, svgId, backgroundColor, type, settingsPath, wardleyCssPath] = process.argv
const { run } = await import(pathToFileURL(module).href)
const pathOf = name => join(import.meta.dirname, name)
const readJson = path => JSON.parse(readFileSync(path, 'utf8'))

const FONT_CSS = pathOf('font/source-sans.css')
const isWardley = /^wardley/.test(type)

/** The module puts a font only into an SVG that has a style sheet. */
const addStyleSheet = path => {
  const font = readFileSync(pathOf('font/SourceSans3VF-Upright.ttf.woff2'), 'base64')
  const css = [
    `/* ${readFileSync(pathOf('font/LICENSE.txt'), 'utf8')} */`,
    readFileSync(FONT_CSS, 'utf8').replace(/url\("[^"]*"\)/, `url("data:font/woff2;base64,${font}")`),
    readFileSync(wardleyCssPath, 'utf8'),
  ].join('\n').replace(/&/g, '&amp;').replace(/</g, '&lt;')
  writeFileSync(path, readFileSync(path, 'utf8').replace(/<svg[^>]*>/, root => `${root}<style>${css}</style>`))
}

try {
  await run(undefined, output, {
    quiet: true,
    puppeteerConfig: { headless: 'shell', ...readJson(pathOf('puppeteer.json')) },
    parseMMDOptions: {
      mermaidConfig: readJson(settingsPath),
      customFontCSS: [FONT_CSS, ...(isWardley ? [wardleyCssPath] : [])].map(path => ({ cssUrl: pathToFileURL(path) })),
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
