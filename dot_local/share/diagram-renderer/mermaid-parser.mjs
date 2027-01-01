// The parsers of the installed Mermaid package. They run without a browser.

import { existsSync, realpathSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { UnsupportedSyntax, parseStatements, readSource } from './mermaid-source.mjs'

/** Bun downloads a package that it does not find, so look for the folder first. */
const packageFolder = (name, start) => {
  for (let folder = start; folder !== dirname(folder); folder = dirname(folder)) {
    const candidate = join(folder, 'node_modules', name)
    if (existsSync(candidate)) return candidate
  }
  throw new Error(`there is no package ${name} near ${start}`)
}

const loadMermaid = async () => {
  try {
    const mmdc = Bun.which('mmdc')
    if (!mmdc) throw new Error('mmdc is not installed')
    const mermaidFolder = packageFolder('mermaid', dirname(realpathSync(mmdc)))
    packageFolder('dompurify', mermaidFolder)
    const { default: purify } = await import(Bun.resolveSync('dompurify', mermaidFolder))
    // It needs a browser. D2 draws all text as plain text, so there is no HTML to clean.
    Object.assign(purify, { addHook: () => {}, removeHook: () => {}, sanitize: text => text })
    const { default: mermaid } = await import(Bun.resolveSync('mermaid', dirname(mermaidFolder)))
    mermaid.initialize({ startOnLoad: false })
    return mermaid
  } catch (error) {
    throw new UnsupportedSyntax(`cannot load the parsers of Mermaid: ${error.message}`)
  }
}

const parseWith = async parse => {
  const mermaid = await loadMermaid()
  try {
    return await parse(mermaid)
  } catch (error) {
    const reason = error.message.split('\n').slice(0, 2).map(line => line.trim()).join(' ')
    throw new UnsupportedSyntax(`cannot parse the source: ${reason}`)
  }
}

/** Some parsers read a line with a direction anywhere in it as only the direction. */
export const checkDirections = source =>
  parseStatements(readSource(source).statements, text => {
    if (/^(?!direction\s).*\bdirection\s+(TB|BT|RL|LR)\b/.test(text)) throw new UnsupportedSyntax('Mermaid reads only the direction')
  })

/** Gives back the `#quot;` form of the entities that Mermaid hides from its parsers. */
export const restoreEntities = value => {
  if (typeof value === 'string') return value.replace(/ﬂ°°?/g, '#').replace(/¶ß/g, ';')
  return Array.isArray(value) ? value.map(restoreEntities) : value
}

/**
 * Returns the title and `db`, the Mermaid object with the parsed diagram. Its text can have
 * entities, which `restoreEntities`, then `labelText` or `literalText` turn into characters.
 */
export const parseMermaid = async source => {
  const { db } = await parseWith(mermaid => mermaid.mermaidAPI.getDiagramFromText(source))
  return { title: readSource(source).title, db }
}

/**
 * Like `parseMermaid`, and `calls` has each call of the parser to `db`, in the order of the source.
 * They show content that `db` changes or drops. Works for the Jison parsers, and for Git graphs and event
 * models, where `restoreEntities` must still run on the text inside the objects.
 */
export const parseMermaidCalls = async source => {
  const calls = []
  const db = await parseWith(async mermaid => {
    const { db: original, parser, text } = await mermaid.mermaidAPI.getDiagramFromText(source)
    original.clear()
    // Some types give a module, whose functions cannot be replaced.
    const isModule = Object.values(Object.getOwnPropertyDescriptors(original)).some(({ get }) => get)
    const db = isModule ? { ...original } : original
    if (isModule) parser.parser.yy = db
    for (const name in db) {
      const method = db[name]
      if (typeof method !== 'function') continue
      db[name] = (...args) => {
        calls.push({ name, args: args.map(restoreEntities) })
        return method.apply(db, args)
      }
    }
    await parser.parse(text)
    return db
  })
  return { title: readSource(source).title, db, calls }
}
