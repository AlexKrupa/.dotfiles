-- Shows a preview in a split next to the text window of its file. Each kind of preview draws its own content.
local M = {}

local MIN_COLUMNS_FOR_RIGHT_SPLIT = 100

---@class PreviewSplit
---@field kind PreviewKind
---@field text_win integer
---@field text_buf integer
---@field win integer
---@field buf integer
---@field is_below boolean

---@class PreviewKind
---@field supports fun(buf: integer): boolean Whether `buf` can have this preview
---@field detect fun(buf: integer, on_found: fun()) Calls `on_found` if the preview opens without a key press
---@field open fun(split: PreviewSplit) Draws the first content
---@field close fun(split: PreviewSplit) Frees the content. The buffer can be invalid.
---@field needs_placeholders? boolean Whether the terminal must support image placeholders

local kinds = {} ---@type PreviewKind[]
local splits = {} ---@type table<integer, PreviewSplit> keyed by `text_win`

---@param split PreviewSplit
local function has_text_window(split)
  local win = split.text_win
  return vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == split.text_buf
end

---@param split PreviewSplit
local function has_preview_window(split)
  return vim.api.nvim_win_is_valid(split.win) and vim.api.nvim_win_get_buf(split.win) == split.buf
end

local function can_have_split(win)
  return vim.api.nvim_win_get_config(win).relative == '' and not vim.wo[win].diff
end

---@param kind PreviewKind
local function terminal_supports(kind)
  return Snacks.image.supports_terminal() and (not kind.needs_placeholders or Snacks.image.terminal.env().placeholders == true)
end

---@return PreviewKind?
local function kind_of(buf)
  if vim.bo[buf].buftype ~= '' or vim.fn.filereadable(vim.api.nvim_buf_get_name(buf)) == 0 then
    return nil
  end
  for _, kind in ipairs(kinds) do
    if kind.supports(buf) then
      return kind
    end
  end
end

---@return PreviewSplit?
local function find_split(tab, buf)
  for _, split in pairs(splits) do
    local is_match = split.text_buf == buf or split.buf == buf
    if is_match and has_text_window(split) and vim.api.nvim_win_get_tabpage(split.text_win) == tab then
      return split
    end
  end
end

local function needs_split(win, buf)
  return vim.api.nvim_get_current_win() == win
    and vim.api.nvim_win_get_buf(win) == buf
    and not vim.b[buf].preview_closed
    and can_have_split(win)
    and not find_split(vim.api.nvim_get_current_tabpage(), buf)
end

---@param split PreviewSplit
local function close(split)
  splits[split.text_win] = nil
  split.kind.close(split)
  if vim.api.nvim_buf_is_valid(split.buf) then
    -- If this is the last window, Neovim keeps it open with a different buffer.
    vim.api.nvim_buf_delete(split.buf, { force = true })
  end
end

---@param kind PreviewKind
local function open(text_win, kind)
  local text_buf = vim.api.nvim_win_get_buf(text_win)
  local buf = vim.api.nvim_create_buf(false, true)
  local file_name = vim.fs.basename(vim.api.nvim_buf_get_name(text_buf))
  vim.api.nvim_buf_set_name(buf, ('preview://%d/%s'):format(buf, file_name))
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'image'
  vim.bo[buf].modifiable = false
  local is_below = vim.api.nvim_win_get_width(text_win) < MIN_COLUMNS_FOR_RIGHT_SPLIT
  local win = vim.api.nvim_open_win(buf, false, { win = text_win, split = is_below and 'below' or 'right' })
  Snacks.util.wo(win, Snacks.image.config.wo or {})
  vim.wo[win][0].cursorline = false
  local split = { kind = kind, text_win = text_win, text_buf = text_buf, win = win, buf = buf, is_below = is_below }
  splits[text_win] = split
  kind.open(split)
end

-- Waits for the terminal detection: snacks remembers the result of an earlier check for the whole session.
---@param kind PreviewKind
---@param on_unsupported? fun()
local function open_if_supported(win, buf, kind, on_unsupported)
  Snacks.image.terminal.detect(function()
    if not needs_split(win, buf) then
      return
    elseif terminal_supports(kind) then
      open(win, kind)
    elseif on_unsupported then
      on_unsupported()
    end
  end)
end

local function update_splits()
  for text_win, split in pairs(splits) do
    local has_text, has_preview = has_text_window(split), has_preview_window(split)
    if has_text and not has_preview then
      vim.b[split.text_buf].preview_closed = true
    end
    if not (has_text and has_preview and can_have_split(text_win)) then
      close(split)
    end
  end

  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local kind = needs_split(win, buf) and kind_of(buf)
  if kind then
    kind.detect(buf, function()
      open_if_supported(win, buf, kind)
    end)
  end
end

local function warn_no_preview()
  vim.notify('No preview for this window', vim.log.levels.WARN)
end

local function toggle()
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local split = find_split(vim.api.nvim_get_current_tabpage(), buf)
  if split then
    vim.b[split.text_buf].preview_closed = true
    close(split)
    return
  end
  local kind = can_have_split(win) and kind_of(buf)
  if kind then
    vim.b[buf].preview_closed = nil
    open_if_supported(win, buf, kind, warn_no_preview)
  else
    warn_no_preview()
  end
end

---@param kind PreviewKind
function M.register(kind)
  table.insert(kinds, kind)
end

---@param split PreviewSplit
function M.is_open(split)
  return splits[split.text_win] == split and has_preview_window(split)
end

---@param split PreviewSplit
---@param lines string[]
function M.set_lines(split, lines)
  vim.bo[split.buf].modifiable = true
  vim.api.nvim_buf_set_lines(split.buf, 0, -1, false, lines)
  vim.bo[split.buf].modifiable = false
end

-- `vim.system`, but a missing program is a failed run and not a Lua error.
---@return vim.SystemObj? process Nil if the program is missing
function M.run(command, options, on_exit)
  local ok, process = pcall(vim.system, command, options, vim.schedule_wrap(on_exit))
  if ok then
    return process
  end
  on_exit { code = 1, stdout = '', stderr = process }
end

local group = vim.api.nvim_create_augroup('preview-split', { clear = true })

vim.api.nvim_create_autocmd({ 'BufWinEnter', 'BufEnter', 'WinClosed', 'BufWritePost' }, {
  desc = 'Open and close previews',
  group = group,
  callback = vim.schedule_wrap(update_splits),
})

vim.api.nvim_create_autocmd('QuitPre', {
  desc = 'Close the preview first, so that :q in the last text window leaves Neovim',
  group = group,
  callback = function()
    local split = splits[vim.api.nvim_get_current_win()]
    if not split then
      return
    end
    close(split)
    -- The user can cancel the quit.
    vim.api.nvim_create_autocmd('SafeState', {
      group = group,
      once = true,
      callback = vim.schedule_wrap(update_splits),
    })
  end,
})

vim.api.nvim_create_autocmd('VimLeavePre', {
  desc = 'Free the content of the previews in all tabs',
  group = group,
  callback = function()
    for _, split in pairs(splits) do
      split.kind.close(split)
    end
  end,
})

vim.keymap.set('n', '<leader>zp', toggle, { desc = 'Toggle Compose or drawable [p]review' })

return M
