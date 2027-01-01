// Theme files for the tests, which must not read the real one.

import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const NAMES = ['background', 'surface', 'foreground', 'comment', 'cyan', 'green', 'orange', 'pink', 'purple', 'red', 'yellow']

const themeOf = (theme, appearance, ...colors) =>
  ({ theme, appearance, palette: Object.fromEntries(NAMES.map((name, index) => [name, colors[index]])) })

export const DRACULA = themeOf('dracula', 'dark',
  '#282a36', '#44475a', '#f8f8f2', '#6272a4', '#8be9fd', '#50fa7b', '#ffb86c', '#ff79c6', '#bd93f9', '#ff5555', '#f1fa8c')
export const CATPPUCCIN_MOCHA = themeOf('catppuccin-mocha', 'dark',
  '#1e1e2e', '#45475a', '#cdd6f4', '#6c7086', '#89dceb', '#a6e3a1', '#fab387', '#f5c2e7', '#cba6f7', '#f38ba8', '#f9e2af')
export const ALUCARD = themeOf('alucard', 'light',
  '#fffbeb', '#cfcfde', '#1f1f1f', '#6c664b', '#036a96', '#14710a', '#a34d14', '#a3144d', '#644ac9', '#cb3a2a', '#846e15')

/** All colors have the same red channel, and so has each mix of them. */
export const SAME_RED = 0x60
export const SAME_RED_DARK = themeOf('same-red-dark', 'dark',
  '#600000', '#602040', '#60ffff', '#606080', '#60e0ff', '#60ff40', '#60c000', '#6080c0', '#60a0ff', '#608000', '#60ff00')
export const SAME_RED_LIGHT = themeOf('same-red-light', 'light',
  '#60ffff', '#60d0e0', '#600000', '#606060', '#604080', '#605000', '#604000', '#600060', '#6020a0', '#602000', '#606000')

/** Writes the file that the renderer reads if XDG_STATE_HOME is `stateFolder`. */
export const writeTheme = (stateFolder, theme) => {
  mkdirSync(join(stateFolder, 'theme'), { recursive: true })
  writeFileSync(join(stateFolder, 'theme/active.json'), JSON.stringify(theme))
}
