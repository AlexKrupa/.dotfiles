// Git graphs to D2 grids: one lane for each branch, and one step for each commit.

import { gridToD2, keepSize, laneColor, textOf, titleOf, transpose } from './d2-grid.mjs'
import { parseMermaidCalls } from './mermaid-parser.mjs'
import { UnsupportedSyntax } from './mermaid-source.mjs'
import { colors } from './theme.mjs'

const COMMIT_CALLS = ['commit', 'merge', 'cherryPick']
const COMMIT_SIZE = { width: 26, height: 26 }
const TURNED = { LR: 'TB', TB: 'LR', BT: 'LR' }

export const readGitGraph = async source => {
  const diagram = await parseMermaidCalls(source)
  const calls = diagram.calls.filter(({ name }) => COMMIT_CALLS.includes(name))
  const commits = diagram.db.getCommitsArray()
  // The parser keeps only the last one of two commits with the same id.
  if (calls.length !== commits.length) throw new UnsupportedSyntax('two commits with the same id')
  return { ...diagram, commits: commits.map((commit, index) => ({ ...commit, call: calls[index] })) }
}

/** The parser makes a random id for a commit without one, so it must not be in the picture. */
const commitText = ({ call: { name, args: [{ id, msg }] } }) =>
  name === 'cherryPick' ? '' : [id, msg].filter(Boolean).map(textOf).join(': ')

const commitCell = ({ type, customType }, color, { NORMAL, REVERSE, HIGHLIGHT, MERGE, CHERRY_PICK }) => {
  const filled = { fill: color, stroke: color }
  const circle = { attributes: { shape: 'circle', ...COMMIT_SIZE } }
  const cells = {
    [NORMAL]: { ...circle, style: filled },
    [REVERSE]: { ...circle, label: '✕', style: { fill: colors().background, stroke: color, 'font-size': 16 } },
    [HIGHLIGHT]: { attributes: { shape: 'square', ...COMMIT_SIZE }, style: filled },
    [MERGE]: { ...circle, style: { fill: colors().background, stroke: color, 'double-border': true } },
    [CHERRY_PICK]: { attributes: { shape: 'diamond', ...COMMIT_SIZE }, style: filled },
  }
  return cells[customType ?? type]
}

export const gitGraphToD2 = (diagram, { isTurned = false }) => {
  const { db, commits } = diagram
  const direction = isTurned ? TURNED[db.getDirection()] : db.getDirection()
  const branches = db.getBranchesAsObjArray().map(({ name }, index) => ({
    name,
    color: laneColor(index),
    cell: { label: textOf(name), attributes: { height: 'fit', width: 'fit' }, style: { stroke: laneColor(index) } },
  }))
  const branchOf = commit => branches.find(({ name }) => name === commit.branch)
  const cells = new Map(commits.map(commit => [commit.id, commitCell(commit, branchOf(commit).color, db.commitType)]))

  // Each commit has two columns: the commit, and its texts. So no line to another branch crosses a text.
  const laneRows = ({ name, cell }) => {
    const isHere = commit => commit.branch === name
    const row = (label, cellsOf) => [label, ...commits.flatMap(commit => (isHere(commit) ? cellsOf(commit) : [null, null]))]
    const textCell = ({ label, ...rest }) => [null, label ? { label, ...rest } : null]
    const tags = row(null, commit => textCell({
      label: commit.tags.map(textOf).join('\n'),
      attributes: { height: 'fit', width: 'fit' },
      style: { 'font-size': 14, bold: false, fill: colors().strongBox, stroke: colors().mutedLine },
    }))
    const texts = row(null, commit => textCell({ label: commitText(commit), attributes: { shape: 'text' }, style: { 'font-size': 16 } }))
    const circles = row(cell, commit => [keepSize(cells.get(commit.id)), null])
    return [tags, texts, circles].filter((row, index) => index === 2 || row.some(Boolean))
  }

  const edges = commits.flatMap(commit => {
    const isCherryPick = commit.type === db.commitType.CHERRY_PICK
    return commit.parents.map((id, index) => {
      const parent = commits.find(other => other.id === id)
      const isOther = index > 0
      return {
        source: cells.get(id),
        target: cells.get(commit.id),
        label: '',
        isDotted: isOther && isCherryPick,
        style: { stroke: branchOf(isOther ? parent : commit).color },
      }
    })
  })
  for (const { name, color, cell } of branches) {
    const first = commits.find(({ branch }) => branch === name)
    if (first) edges.push({ source: cell, target: cells.get(first.id), label: '', isDotted: true, style: { stroke: color } })
  }

  const between = lanes => lanes.flatMap((lane, index) => (index === 0 ? lane : [[null], ...lane]))
  const rows = {
    LR: () => between(branches.map(laneRows)),
    // The texts are to the right of a vertical lane.
    TB: () => transpose(between(branches.map(branch => laneRows(branch).toReversed()))),
    BT: () => transpose(between(branches.map(branch => laneRows(branch).toReversed()))).toReversed(),
  }
  return gridToD2({ title: titleOf(diagram), options: { 'horizontal-gap': 8, 'vertical-gap': 4 }, rows: rows[direction](), edges })
}
