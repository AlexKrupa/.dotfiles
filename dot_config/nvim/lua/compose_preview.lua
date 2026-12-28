-- Shows the rendered `@Preview` functions of a Kotlin file in a split next to its code.
local layout = require 'compose_preview.layout'
local preview_split = require 'preview_split'
local renderer = require 'compose_preview.renderer'
local source = require 'compose_preview.source'
local terminal_image = require 'compose_preview.terminal_image'

---@class ComposePreview: PreviewSplit
---@field project ComposeProject
---@field request ComposeRequest
---@field errors string[]
---@field groups? ComposePreviewGroup[] Nil before the first good build
---@field group_rows integer[] The 0-based row of each group in the split
---@field images LayoutImage[] The images in the split
---@field folder? string The folder with the image files
---@field cursor_fqn? string The last preview function that had the cursor

---@class ComposePreviewGroup: LayoutGroup
---@field fqn string

local previews = {} ---@type table<ComposePreview, true>
local namespace = vim.api.nvim_create_namespace 'compose-preview'

---@param preview ComposePreview
local function function_at_cursor(preview)
  local row = vim.api.nvim_win_get_cursor(preview.text_win)[1] - 1
  local fqns = {}
  for _, group in ipairs(preview.groups or {}) do
    fqns[group.fqn] = true
  end
  for _, fn in ipairs(source.functions(preview.text_buf)) do
    if fqns[fn.fqn] and fn.first_row <= row and row <= fn.last_row then
      return fn.fqn
    end
  end
end

-- The group at a row of the split, or nil above the first group.
---@param preview ComposePreview
---@return integer?
local function group_index_at(preview, row)
  for index = #preview.group_rows, 1, -1 do
    if preview.group_rows[index] <= row then
      return index
    end
  end
end

-- A terminal has little memory for images: herdr has 64 MB for each pane, which is about 6 phone screens.
---@param preview ComposePreview
local function show_visible_images(preview)
  local window = vim.fn.getwininfo(preview.win)[1]
  local is_current_tab = window.tabnr == vim.fn.tabpagenr()
  local first_row = window.topline - 1
  local function is_visible(placed)
    return is_current_tab and placed.row < first_row + window.height and placed.row + placed.row_count > first_row
  end
  for _, placed in ipairs(preview.images) do
    if not is_visible(placed) then
      terminal_image.hide(placed.image)
    end
  end
  for _, placed in ipairs(preview.images) do
    if is_visible(placed) then
      terminal_image.show(placed.image, placed.column_count, placed.row_count)
    end
  end
end

---@param preview ComposePreview
local function scroll_to_row(preview, row)
  vim.api.nvim_win_call(preview.win, function()
    vim.fn.winrestview { topline = row + 1, lnum = row + 1, col = 0, leftcol = 0 }
  end)
  show_visible_images(preview)
end

---@param preview ComposePreview
local function scroll_to_function(preview, fqn)
  for index, group in ipairs(preview.groups or {}) do
    if group.fqn == fqn then
      scroll_to_row(preview, preview.group_rows[index])
    end
  end
end

---@param preview ComposePreview
local function update_title(preview, is_building)
  vim.wo[preview.win][0].winbar = is_building and '%#DiagnosticWarn#Building...' or '%#Comment#Compose previews'
end

---@param preview ComposePreview
local function draw(preview)
  local window = vim.fn.getwininfo(preview.win)[1]
  local cell = Snacks.image.terminal.size()
  local arranged = layout.arrange(preview.errors, preview.groups or {}, {
    columns = window.width - window.textoff,
    rows = not preview.is_below and window.height or nil,
    cell_width = cell.cell_width,
    cell_height = cell.cell_height,
    max_cells = terminal_image.MAX_CELLS,
  })
  if preview.groups and #preview.groups == 0 then
    table.insert(arranged.lines, 'No previews')
  end
  preview.group_rows = arranged.group_rows
  preview.images = arranged.images

  vim.api.nvim_buf_clear_namespace(preview.buf, namespace, 0, -1)
  preview_split.set_lines(preview, arranged.lines)
  for _, text in ipairs(arranged.texts) do
    local options = { end_col = text.last, hl_group = text.highlight }
    vim.api.nvim_buf_set_extmark(preview.buf, namespace, text.row, text.first, options)
  end
  for _, placed in ipairs(arranged.images) do
    for index, cells in ipairs(terminal_image.placeholders(placed.image, placed.column_count, placed.row_count)) do
      vim.api.nvim_buf_set_extmark(preview.buf, namespace, placed.row + index - 1, 0, {
        virt_text = { cells },
        virt_text_win_col = placed.column,
      })
    end
  end
end

-- Draws the result of `change`, and keeps the same group at the top of the window.
---@param preview ComposePreview
---@param change? fun()
local function redraw(preview, change)
  local top_row = vim.fn.getwininfo(preview.win)[1].topline - 1
  local top_index = group_index_at(preview, top_row)
  local top_fqn = top_index and preview.groups[top_index].fqn
  local offset = top_index and top_row - preview.group_rows[top_index]
  if change then
    change()
  end
  draw(preview)

  for index, group in ipairs(preview.groups or {}) do
    if group.fqn == top_fqn then
      local next_row = preview.group_rows[index + 1] or vim.api.nvim_buf_line_count(preview.buf)
      scroll_to_row(preview, math.min(preview.group_rows[index] + offset, next_row - 1))
      return
    end
  end
  scroll_to_row(preview, 0)
  if #preview.errors == 0 then
    scroll_to_function(preview, preview.cursor_fqn)
  end
end

---@param preview ComposePreview
local function free_images(preview)
  for _, placed in ipairs(preview.images) do
    terminal_image.hide(placed.image)
  end
  if preview.folder then
    vim.fn.delete(preview.folder, 'rf')
  end
end

---@param group ComposeGroup
---@return ComposePreviewGroup
local function load_images(group)
  local items = vim.tbl_map(function(image)
    local loaded = not image.issue and terminal_image.new(image.path) or nil
    return { label = image.label, issue = image.issue, image = loaded }
  end, group.images)
  return { fqn = group.fqn, name = group.fqn:match '[^.]+$', items = items }
end

---@param preview ComposePreview
---@param result ComposeResult
local function show_result(preview, result)
  update_title(preview, renderer.is_waiting(preview.request))
  if result.errors then
    preview.errors = result.errors
    draw(preview)
    scroll_to_row(preview, 0)
    return
  end
  redraw(preview, function()
    free_images(preview)
    preview.errors = {}
    preview.groups = vim.tbl_map(load_images, result.groups)
    preview.folder = result.folder
    preview.cursor_fqn = function_at_cursor(preview) or preview.cursor_fqn
  end)
end

---@param preview ComposePreview
local function render(preview)
  update_title(preview, true)
  renderer.enqueue(preview.request)
end

local function go_to_function()
  local buf = vim.api.nvim_get_current_buf()
  local preview = vim.iter(previews):find(function(open_preview)
    return open_preview.buf == buf
  end)
  local index = preview and group_index_at(preview, vim.api.nvim_win_get_cursor(0)[1] - 1)
  if not index then
    return
  end
  for _, fn in ipairs(source.functions(preview.text_buf)) do
    if fn.fqn == preview.groups[index].fqn then
      vim.api.nvim_set_current_win(preview.text_win)
      vim.cmd "normal! m'"
      vim.api.nvim_win_set_cursor(preview.text_win, { fn.name_row + 1, fn.name_column })
      vim.cmd 'normal! zv'
      return
    end
  end
end

-- Whether a change of the file can change a preview.
local function is_source(file)
  return file:match '%.kt$' ~= nil or file:match '/res/' ~= nil or file:match '/composeResources/' ~= nil
end

preview_split.register {
  needs_placeholders = true,
  supports = function(buf)
    local file = vim.api.nvim_buf_get_name(buf)
    return file:match '%.kt$' ~= nil and renderer.find_project(file) ~= nil
  end,
  detect = source.detect_previews,
  open = function(preview)
    ---@cast preview ComposePreview
    preview.project = assert(renderer.find_project(vim.api.nvim_buf_get_name(preview.text_buf)))
    preview.errors = {}
    preview.group_rows = {}
    preview.images = {}
    preview.request = {
      project = preview.project,
      get_fqns = function()
        return vim.tbl_map(function(fn)
          return fn.fqn
        end, source.functions(preview.text_buf))
      end,
      on_done = function(result)
        if preview_split.is_open(preview) then
          show_result(preview, result)
        elseif result.folder then
          vim.fn.delete(result.folder, 'rf')
        end
      end,
    }
    previews[preview] = true

    local window_options = vim.wo[preview.win][0]
    window_options.wrap = true
    window_options.linebreak = true
    -- Without this, a group cannot scroll to the top of the window.
    window_options.scrolloff = 0
    window_options.fillchars = 'eob: '
    vim.keymap.set('n', '<CR>', go_to_function, { buffer = preview.buf, desc = 'Go to the preview function' })
    render(preview)
  end,
  close = function(preview)
    ---@cast preview ComposePreview
    previews[preview] = nil
    renderer.cancel(preview.request)
    free_images(preview)
  end,
}

local group = vim.api.nvim_create_augroup('compose-preview', { clear = true })

vim.api.nvim_create_autocmd('BufWritePost', {
  desc = 'Render the Compose previews of the same Gradle project',
  group = group,
  callback = function(event)
    local file = vim.api.nvim_buf_get_name(event.buf)
    for preview in pairs(previews) do
      if is_source(file) and vim.fs.relpath(preview.project.root, file) and preview_split.is_open(preview) then
        render(preview)
      end
    end
  end,
})

vim.api.nvim_create_autocmd('VimLeavePre', {
  desc = 'Remove the Compose previews from the memory of the terminal',
  group = group,
  callback = function()
    vim.iter(vim.tbl_keys(previews)):each(free_images)
  end,
})

vim.api.nvim_create_autocmd('CursorMoved', {
  desc = 'Scroll the Compose previews to the function at the cursor',
  group = group,
  callback = function()
    local win = vim.api.nvim_get_current_win()
    for preview in pairs(previews) do
      if preview.text_win == win and preview_split.is_open(preview) then
        local fqn = function_at_cursor(preview)
        if fqn and fqn ~= preview.cursor_fqn then
          preview.cursor_fqn = fqn
          scroll_to_function(preview, fqn)
        end
      end
    end
  end,
})

vim.api.nvim_create_autocmd('WinResized', {
  desc = 'Arrange the Compose previews for the new window size',
  group = group,
  callback = function()
    for preview in pairs(previews) do
      if vim.tbl_contains(vim.v.event.windows, preview.win) and preview_split.is_open(preview) then
        redraw(preview)
      end
    end
  end,
})

vim.api.nvim_create_autocmd({ 'WinScrolled', 'TabEnter' }, {
  desc = 'Show the Compose previews that are on the screen',
  group = group,
  callback = function()
    for preview in pairs(previews) do
      if preview_split.is_open(preview) then
        show_visible_images(preview)
      end
    end
  end,
})
