-- Shows SVG files and Android vector drawables as images in a split next to their text.
local MIN_COLUMNS_FOR_RIGHT_SPLIT = 100

---@class DrawablePreview
---@field text_win integer
---@field text_buf integer
---@field win integer
---@field buf integer
---@field render_count integer
---@field image_file? string
---@field placement? snacks.image.Placement

---@type table<integer, DrawablePreview> keyed by `text_win`
local previews = {}

local function file_of(buf)
  return vim.api.nvim_buf_get_name(buf)
end

local function root_element(buf)
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, 200, false), '\n')
  local position = 1
  while true do
    position = text:find('%S', position) or #text + 1
    local rest = text:sub(position, position + 3)
    local closing = rest == '<!--' and '-->' or rest:match '^<%?' and '?>' or rest:match '^<!' and '>'
    if not closing then
      return text:match('^<([%w_:.-]+)', position)
    end
    local _, last = text:find(closing, position, true)
    if not last then
      return nil
    end
    position = last + 1
  end
end

local function is_drawable(buf)
  local file = file_of(buf)
  if vim.bo[buf].buftype ~= '' or vim.fn.filereadable(file) == 0 then
    return false
  end
  if file:match '%.svg$' then
    return true
  end
  local root = file:match '%.xml$' and root_element(buf)
  return root == 'vector' or root == 'animated-vector'
end

---@param preview DrawablePreview
local function has_text_window(preview)
  local win = preview.text_win
  return vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == preview.text_buf
end

---@param preview DrawablePreview
local function has_preview_window(preview)
  return vim.api.nvim_win_is_valid(preview.win) and vim.api.nvim_win_get_buf(preview.win) == preview.buf
end

local function can_have_preview(win)
  return vim.api.nvim_win_get_config(win).relative == '' and not vim.wo[win].diff
end

---@return DrawablePreview?
local function find_preview(tab, buf)
  for _, preview in pairs(previews) do
    local is_match = preview.text_buf == buf or preview.buf == buf
    if is_match and has_text_window(preview) and vim.api.nvim_win_get_tabpage(preview.text_win) == tab then
      return preview
    end
  end
end

---@param preview DrawablePreview
local function clear_image(preview)
  if preview.placement then
    preview.placement:close()
    -- snacks keeps a small file with the image size in its cache.
    for _, step in ipairs(preview.placement.img._convert.steps) do
      vim.fn.delete(step.file)
    end
    preview.placement = nil
  end
  if preview.image_file then
    vim.fn.delete(preview.image_file)
    preview.image_file = nil
  end
  if vim.api.nvim_buf_is_valid(preview.buf) then
    vim.api.nvim_buf_clear_namespace(preview.buf, Snacks.image.placement.ns, 0, -1)
    vim.bo[preview.buf].modifiable = true
    vim.api.nvim_buf_set_lines(preview.buf, 0, -1, false, {})
    vim.bo[preview.buf].modifiable = false
  end
end

---@param preview DrawablePreview
local function close(preview)
  previews[preview.text_win] = nil
  clear_image(preview)
  if vim.api.nvim_buf_is_valid(preview.buf) then
    -- If this is the last window, Neovim keeps it open with a different buffer.
    vim.api.nvim_buf_delete(preview.buf, { force = true })
  end
end

-- snacks does not remove its loading text, which shows next to a narrow image.
---@param placement snacks.image.Placement
local function remove_loading_text(placement)
  local namespace = Snacks.image.placement.ns
  for _, extmark in ipairs(vim.api.nvim_buf_get_extmarks(placement.buf, namespace, 0, -1, {})) do
    if not vim.tbl_contains(placement.eids, extmark[1]) then
      vim.api.nvim_buf_del_extmark(placement.buf, namespace, extmark[1])
    end
  end
end

---@param preview DrawablePreview
local function show_error(preview, message)
  clear_image(preview)
  vim.bo[preview.buf].modifiable = true
  vim.api.nvim_buf_set_lines(preview.buf, 0, -1, false, vim.split('No preview:\n\n' .. vim.trim(message), '\n'))
  vim.bo[preview.buf].modifiable = false
  vim.wo[preview.win][0].wrap = true
end

-- `vim.system`, but a missing program is a failed run and not a Lua error.
local function run(command, options, on_exit)
  local ok, err = pcall(vim.system, command, options, vim.schedule_wrap(on_exit))
  if not ok then
    on_exit { code = 1, stdout = '', stderr = err }
  end
end

---@param preview DrawablePreview
local function render(preview)
  if not has_preview_window(preview) then
    return
  end
  preview.render_count = preview.render_count + 1
  local render_index = preview.render_count
  local function is_stale()
    local is_open = previews[preview.text_win] == preview and has_preview_window(preview)
    return not is_open or preview.render_count ~= render_index
  end

  local source = file_of(preview.text_buf)
  -- snacks caches images by path, so each render needs a new one.
  local image_file = vim.fn.tempname() .. '.png'
  local cell = Snacks.image.terminal.size()
  local width = math.floor(vim.api.nvim_win_get_width(preview.win) * cell.cell_width)
  local height = math.floor(vim.api.nvim_win_get_height(preview.win) * cell.cell_height)

  local function draw(svg_file, svg)
    local command = { 'resvg', '--quiet', '-w', tostring(width), '-h', tostring(height), svg_file, image_file }
    run(command, { stdin = svg }, function(result)
      if is_stale() then
        vim.fn.delete(image_file)
      elseif result.code ~= 0 then
        show_error(preview, result.stderr)
      else
        clear_image(preview)
        preview.image_file = image_file
        preview.placement = Snacks.image.placement.new(preview.buf, image_file, {
          conceal = true,
          auto_resize = true,
          on_update = remove_loading_text,
        })
      end
    end)
  end

  if source:match '%.svg$' then
    draw(source)
    return
  end
  run({ 'avd2svg', source }, { text = true }, function(result)
    if is_stale() then
      return
    elseif result.code ~= 0 then
      show_error(preview, result.stderr)
    else
      draw('-', result.stdout)
    end
  end)
end

local function open(text_win)
  local text_buf = vim.api.nvim_win_get_buf(text_win)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, ('preview://%d/%s'):format(buf, vim.fs.basename(file_of(text_buf))))
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'image'
  local is_wide = vim.api.nvim_win_get_width(text_win) >= MIN_COLUMNS_FOR_RIGHT_SPLIT
  local win = vim.api.nvim_open_win(buf, false, { win = text_win, split = is_wide and 'right' or 'below' })
  Snacks.util.wo(win, Snacks.image.config.wo or {})
  vim.wo[win][0].cursorline = false
  previews[text_win] = { text_win = text_win, text_buf = text_buf, win = win, buf = buf, render_count = 0 }
  render(previews[text_win])
end

local function update_previews()
  for text_win, preview in pairs(previews) do
    local has_text, has_preview = has_text_window(preview), has_preview_window(preview)
    if has_text and not has_preview then
      vim.b[preview.text_buf].drawable_preview_closed = true
    end
    if not (has_text and has_preview and can_have_preview(text_win)) then
      close(preview)
    end
  end

  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.b[buf].drawable_preview_closed or not can_have_preview(win) or not is_drawable(buf) then
    return
  end
  Snacks.image.terminal.detect(function()
    local is_current = vim.api.nvim_get_current_win() == win and vim.api.nvim_win_get_buf(win) == buf
    local has_preview = find_preview(vim.api.nvim_get_current_tabpage(), buf) ~= nil
    if is_current and not has_preview and Snacks.image.supports_terminal() then
      open(win)
    end
  end)
end

local function toggle()
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local preview = find_preview(vim.api.nvim_get_current_tabpage(), buf)
  if preview then
    vim.b[preview.text_buf].drawable_preview_closed = true
    close(preview)
  elseif is_drawable(buf) and can_have_preview(win) and Snacks.image.supports_terminal() then
    vim.b[buf].drawable_preview_closed = nil
    update_previews()
  else
    vim.notify('No drawable preview for this window', vim.log.levels.WARN)
  end
end

local group = vim.api.nvim_create_augroup('drawable-preview', { clear = true })

vim.api.nvim_create_autocmd({ 'BufWinEnter', 'BufEnter', 'WinClosed', 'BufWritePost' }, {
  desc = 'Open and close drawable previews',
  group = group,
  callback = vim.schedule_wrap(update_previews),
})

vim.api.nvim_create_autocmd({ 'BufWritePost', 'BufReadPost' }, {
  desc = 'Update drawable previews',
  group = group,
  callback = function(event)
    for _, preview in pairs(previews) do
      if preview.text_buf == event.buf then
        render(preview)
      end
    end
  end,
})

vim.api.nvim_create_autocmd('QuitPre', {
  desc = 'Close the drawable preview first, so that :q in the last text window leaves Neovim',
  group = group,
  callback = function()
    local preview = previews[vim.api.nvim_get_current_win()]
    if not preview then
      return
    end
    close(preview)
    -- The user can cancel the quit.
    vim.api.nvim_create_autocmd('SafeState', {
      group = group,
      once = true,
      callback = vim.schedule_wrap(update_previews),
    })
  end,
})

vim.keymap.set('n', '<leader>zp', toggle, { desc = 'Toggle drawable [p]review' })
