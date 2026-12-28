-- Shows SVG files and Android vector drawables as images in a split next to their text.
local preview_split = require 'preview_split'

---@class DrawablePreview: PreviewSplit
---@field render_count integer
---@field image_file? string
---@field placement? snacks.image.Placement

local previews = {} ---@type table<DrawablePreview, true>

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
  if file:match '%.svg$' then
    return true
  end
  local root = file:match '%.xml$' and root_element(buf)
  return root == 'vector' or root == 'animated-vector'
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
    preview_split.set_lines(preview, {})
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
  preview_split.set_lines(preview, vim.split('No preview:\n\n' .. vim.trim(message), '\n'))
  vim.wo[preview.win][0].wrap = true
end

---@param preview DrawablePreview
local function render(preview)
  if not preview_split.is_open(preview) then
    return
  end
  preview.render_count = preview.render_count + 1
  local render_index = preview.render_count
  local function is_stale()
    return not preview_split.is_open(preview) or preview.render_count ~= render_index
  end

  local source = file_of(preview.text_buf)
  -- snacks caches images by path, so each render needs a new one.
  local image_file = vim.fn.tempname() .. '.png'
  local cell = Snacks.image.terminal.size()
  local width = math.floor(vim.api.nvim_win_get_width(preview.win) * cell.cell_width)
  local height = math.floor(vim.api.nvim_win_get_height(preview.win) * cell.cell_height)

  local function draw(svg_file, svg)
    local command = { 'resvg', '--quiet', '-w', tostring(width), '-h', tostring(height), svg_file, image_file }
    preview_split.run(command, { stdin = svg }, function(result)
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
  preview_split.run({ 'avd2svg', source }, { text = true }, function(result)
    if is_stale() then
      return
    elseif result.code ~= 0 then
      show_error(preview, result.stderr)
    else
      draw('-', result.stdout)
    end
  end)
end

preview_split.register {
  supports = is_drawable,
  detect = function(_, on_found)
    on_found()
  end,
  open = function(preview)
    ---@cast preview DrawablePreview
    preview.render_count = 0
    previews[preview] = true
    render(preview)
  end,
  close = function(preview)
    previews[preview] = nil
    clear_image(preview)
  end,
}

vim.api.nvim_create_autocmd({ 'BufWritePost', 'BufReadPost' }, {
  desc = 'Update drawable previews',
  group = vim.api.nvim_create_augroup('drawable-preview', { clear = true }),
  callback = function(event)
    for preview in pairs(previews) do
      if preview.text_buf == event.buf then
        render(preview)
      end
    end
  end,
})
