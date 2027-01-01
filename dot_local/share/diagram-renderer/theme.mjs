// The colors of a picture: the palette of the active theme, and the role that each color has.

import { readFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'

const THEME_FILE = join(process.env.XDG_STATE_HOME || join(homedir(), '.local/state'), 'theme/active.json')
const PALETTE_NAMES = [
  'background', 'surface', 'foreground', 'comment', 'cyan', 'green', 'orange', 'pink', 'purple', 'red', 'yellow',
]
const MIN_TEXT_CONTRAST = 3
const MIN_LINE_CONTRAST = 1.5

const channelsOf = color => color.match(/[0-9a-f]{2}/gi).map(channel => parseInt(channel, 16))

/** `share` is the part of `target` in the result, from 0 to 1. */
const mix = (source, target, share) => {
  const targets = channelsOf(target)
  const channels = channelsOf(source).map((channel, index) => Math.round(channel + (targets[index] - channel) * share))
  return `#${channels.map(channel => channel.toString(16).padStart(2, '0')).join('')}`
}

const linearChannel = value => (value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4)

const luminance = color => {
  const [red, green, blue] = channelsOf(color).map(channel => linearChannel(channel / 255))
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue
}

/** From 1 to 21, as in WCAG. */
const contrast = (...colors) => {
  const [dark, light] = colors.map(luminance).sort((left, right) => left - right)
  return (light + 0.05) / (dark + 0.05)
}

const rolesOf = ({ background, surface, foreground, comment, cyan, green, orange, pink, purple, red, yellow }) => {
  const series = [
    purple, cyan, orange, green, pink, yellow,
    mix(purple, cyan, 0.5), mix(purple, red, 0.5), mix(orange, green, 0.5),
    mix(cyan, yellow, 0.5), mix(orange, pink, 0.5), mix(purple, green, 0.5),
  ]
  const tint = color => mix(background, color, 0.25)
  const numbered = (name, values) => Object.fromEntries(values.map((value, index) => [`${name}${index + 1}`, value]))
  const lowestContrast = text => Math.min(...series.map(fill => contrast(text, fill)))
  return {
    background,
    text: foreground,
    mutedText: mix(foreground, background, 0.15),
    line: purple,
    mutedLine: comment,
    frame: mix(background, surface, 0.2),
    box: mix(background, surface, 0.5),
    strongBox: surface,
    activeBox: tint(cyan),
    criticalBox: tint(red),
    tableHeader: mix(comment, background, 0.3),
    added: green,
    removed: red,
    changed: yellow,
    affected: orange,
    onSeries: lowestContrast(background) > lowestContrast(foreground) ? background : foreground,
    ...numbered('series', series),
    ...numbered('tint', series.map(tint)),
  }
}

let givenTheme

/** Uses this content of the theme file, so that a switch after the caller read it has no effect. */
export const useTheme = content => {
  givenTheme = content
}

const readTheme = () => {
  let theme
  try {
    theme = JSON.parse(givenTheme ?? readFileSync(THEME_FILE, 'utf8'))
  } catch (error) {
    throw new Error(`cannot read the theme file ${THEME_FILE}: ${error.message}`)
  }
  const { appearance, palette } = theme ?? {}
  if (!['dark', 'light'].includes(appearance)) throw new Error(`the theme file ${THEME_FILE} has no valid appearance`)
  const invalid = PALETTE_NAMES.filter(name => !/^#[0-9a-f]{6}$/i.test(palette?.[name]))
  if (invalid.length) throw new Error(`the theme file ${THEME_FILE} has no valid color for ${invalid.join(', ')}`)
  return {
    isDark: appearance === 'dark',
    colors: rolesOf(palette),
    key: JSON.stringify([appearance, PALETTE_NAMES.map(name => palette[name])]),
  }
}

let activeTheme

/** Reads the file only once, so a switch cannot mix two themes in one picture. */
export const theme = () => (activeTheme ??= readTheme())

export const colors = () => theme().colors

/** Replaces each `$role` in a template. */
export const withColors = template => template.replace(/\$(\w+)/g, (_, role) => {
  if (!colors()[role]) throw new Error(`unknown color role ${role}`)
  return colors()[role]
})

/** The background or the text color, for text on `fill`. */
export const textOn = fill => {
  const { background, text } = colors()
  return contrast(background, fill) > contrast(text, fill) ? background : text
}

export const isReadable = (text, fill) => contrast(text, fill) >= MIN_TEXT_CONTRAST
export const isVisible = line => contrast(line, colors().background) >= MIN_LINE_CONTRAST
