-- Dracula Alucard (https://draculatheme.com/spec) with the highlight groups of dracula.nvim.
-- `require('dracula').load` is not used, because it always sets a dark background.

local colors = {
  bg = '#FFFBEB',
  fg = '#1F1F1F',
  selection = '#E2DECA',
  comment = '#6C664B',
  red = '#CB3A2A',
  orange = '#A34D14',
  yellow = '#846E15',
  green = '#14710A',
  purple = '#644AC9',
  cyan = '#036A96',
  pink = '#A3144D',
  bright_red = '#D74C3D',
  bright_green = '#198D0C',
  bright_yellow = '#9E841A',
  bright_blue = '#7862D0',
  bright_magenta = '#BF185A',
  bright_cyan = '#047FB4',
  bright_white = '#2C2B31',
  menu = '#EFEDDC',
  visual = '#CFCFDE',
  gutter_fg = '#BCBAB3',
  nontext = '#BCBAB3',
  white = '#2C2B31',
  black = '#DEDCCF',
}

-- Groups with colors that fit only a dark background.
local overrides = {
  GitSignsAddLn = { fg = colors.bg, bg = colors.bright_green },
  GitSignsChangeLn = { fg = colors.bg, bg = colors.cyan },
  GitSignsDeleteLn = { fg = colors.bg, bg = colors.bright_red },
  IncSearch = { fg = colors.bg, bg = colors.purple },
  LspInlayHint = { fg = colors.comment, bg = colors.menu },
  MiniIndentscopeSymbol = { fg = colors.pink },
  MiniIndentscopeSymbolOff = { fg = colors.pink },
  MiniStatuslineModeCommand = { fg = colors.bg, bg = colors.cyan, bold = true },
  MiniStatuslineModeInsert = { fg = colors.bg, bg = colors.green, bold = true },
  MiniStatuslineModeNormal = { fg = colors.bg, bg = colors.purple, bold = true },
  MiniStatuslineModeReplace = { fg = colors.bg, bg = colors.yellow, bold = true },
  MiniStatuslineModeVisual = { fg = colors.bg, bg = colors.pink, bold = true },
  NotifyErrorBorder = { fg = colors.red },
  NotifyInfoBorder = { fg = colors.green },
  NotifyWarnBorder = { fg = colors.orange },
  QuickFixLine = { fg = colors.bg, bg = colors.yellow },
  Search = { fg = colors.bg, bg = colors.orange },
  WildMenu = { fg = colors.bg, bg = colors.white },
}

vim.cmd.highlight 'clear'
vim.o.background = 'light'
vim.o.termguicolors = true
vim.g.colors_name = 'alucard'

local groups = require('dracula.groups').setup { colors = colors }
for group, settings in pairs(vim.tbl_extend('force', groups, overrides)) do
  vim.api.nvim_set_hl(0, group, settings)
end

local terminal_colors = {
  colors.bg,
  colors.red,
  colors.green,
  colors.yellow,
  colors.purple,
  colors.pink,
  colors.cyan,
  colors.fg,
  colors.comment,
  colors.bright_red,
  colors.bright_green,
  colors.bright_yellow,
  colors.bright_blue,
  colors.bright_magenta,
  colors.bright_cyan,
  colors.bright_white,
}
for index, color in ipairs(terminal_colors) do
  vim.g['terminal_color_' .. index - 1] = color
end
