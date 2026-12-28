-- Arranges preview images and texts in rows. It has no effect on windows or buffers.
local M = {}

local COLUMN_GAP = 2
local MAX_ISSUE_WIDTH = 60
-- The rows of a group above its images: the function name and the preview names.
local TITLE_ROWS = 2

---@class LayoutItem
---@field label string
---@field image? TerminalImage
---@field issue? string

---@class LayoutGroup
---@field name string
---@field items LayoutItem[]

---@class LayoutSize
---@field columns integer
---@field rows? integer The images of a group fit this height. Nil if they fit only the width.
---@field cell_width number in pixels
---@field cell_height number in pixels
---@field max_cells integer

---@class LayoutImage
---@field image TerminalImage
---@field row integer 0-based
---@field column integer 0-based
---@field column_count integer
---@field row_count integer

---@class LayoutText
---@field row integer 0-based
---@field first integer 0-based byte
---@field last integer 0-based byte, exclusive
---@field highlight string

---@class Layout
---@field lines string[]
---@field texts LayoutText[]
---@field images LayoutImage[]
---@field group_rows integer[] The 0-based row of each group title

---@return string[]
local function wrap(text, width)
  local lines = {}
  for _, paragraph in ipairs(vim.split(vim.trim(text), '\n')) do
    local rest = vim.trim(paragraph)
    repeat
      local part = vim.fn.strcharpart(rest, 0, width)
      if #part < #rest and rest:sub(#part + 1, #part + 1) ~= ' ' then
        part = part:match '^(.*%S)%s+%S*$' or part
      end
      table.insert(lines, vim.trim(part))
      rest = vim.trim(rest:sub(#part + 1))
    until rest == ''
  end
  return lines
end

-- Rounds the width down and the height up: the terminal keeps the proportions, so the image does not grow.
---@param image TerminalImage
---@param size LayoutSize
local function fit(image, size)
  local max_columns = math.min(size.columns, size.max_cells)
  local max_rows = math.min(size.rows and math.max(1, size.rows - TITLE_ROWS) or math.huge, size.max_cells)
  local max_width, max_height = max_columns * size.cell_width, max_rows * size.cell_height
  local scale = math.min(1, max_width / image.width, max_height / image.height)
  local rounding_error = 1e-6
  local column_count = math.floor(image.width * scale / size.cell_width + rounding_error)
  local row_count = math.ceil(image.height * scale / size.cell_height - rounding_error)
  return math.max(1, column_count), math.max(1, row_count)
end

---@param item LayoutItem
---@param size LayoutSize
local function measure(item, size)
  local box = { image = item.image, label = vim.fn.strcharpart(item.label, 0, size.columns), issue_lines = {} }
  local width
  if item.image then
    box.column_count, box.row_count = fit(item.image, size)
    width = box.column_count
  else
    box.issue_lines = wrap(item.issue, math.min(size.columns, MAX_ISSUE_WIDTH))
    box.row_count = #box.issue_lines
    width = vim.iter(box.issue_lines):map(vim.api.nvim_strwidth):fold(0, math.max)
  end
  box.width = math.max(width, vim.api.nvim_strwidth(box.label))
  return box
end

-- Puts the boxes side by side, and starts a new row when the next box does not fit.
local function to_rows(boxes, columns)
  local rows = {}
  local column = 0
  for _, box in ipairs(boxes) do
    if #rows == 0 or column + box.width > columns then
      table.insert(rows, {})
      column = 0
    end
    box.column = column
    table.insert(rows[#rows], box)
    column = column + box.width + COLUMN_GAP
  end
  return rows
end

---@param layout Layout
---@param get_text fun(box: table): string
local function add_line(layout, row, highlight, get_text)
  local line = ''
  for _, box in ipairs(row) do
    local text = get_text(box)
    if text ~= '' then
      line = line .. (' '):rep(box.column - vim.api.nvim_strwidth(line))
      local mark = { row = #layout.lines, first = #line, last = #line + #text, highlight = highlight }
      table.insert(layout.texts, mark)
      line = line .. text
    end
  end
  table.insert(layout.lines, line)
end

---@param layout Layout
local function add_row(layout, row)
  local has_labels = vim.iter(row):any(function(box)
    return box.label ~= ''
  end)
  if has_labels then
    add_line(layout, row, 'Comment', function(box)
      return box.label
    end)
  end
  for _, box in ipairs(row) do
    if box.image then
      table.insert(layout.images, {
        image = box.image,
        row = #layout.lines,
        column = box.column,
        column_count = box.column_count,
        row_count = box.row_count,
      })
    end
  end
  local row_count = vim.iter(row):fold(0, function(count, box)
    return math.max(count, box.row_count)
  end)
  for index = 1, row_count do
    add_line(layout, row, 'DiagnosticError', function(box)
      return box.issue_lines[index] or ''
    end)
  end
end

---@param errors string[] shown above the groups
---@param groups LayoutGroup[]
---@param size LayoutSize
---@return Layout
function M.arrange(errors, groups, size)
  local layout = { lines = {}, texts = {}, images = {}, group_rows = {} }
  local function add_text(text, highlight)
    table.insert(layout.texts, { row = #layout.lines, first = 0, last = #text, highlight = highlight })
    table.insert(layout.lines, text)
  end

  for _, message in ipairs(errors) do
    add_text(message, 'DiagnosticError')
  end
  if #errors > 0 then
    table.insert(layout.lines, '')
  end
  for index, group in ipairs(groups) do
    if index > 1 then
      table.insert(layout.lines, '')
    end
    table.insert(layout.group_rows, #layout.lines)
    add_text(group.name, 'Title')
    local boxes = vim.tbl_map(function(item)
      return measure(item, size)
    end, group.items)
    for _, row in ipairs(to_rows(boxes, size.columns)) do
      add_row(layout, row)
    end
  end
  return layout
end

return M
