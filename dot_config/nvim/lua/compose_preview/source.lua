-- Reads preview functions and annotations from Kotlin source code.
local M = {}

---@class ComposeFunction
---@field fqn string The JVM name, as in `android preview list`
---@field first_row integer 0-based, includes the annotations
---@field last_row integer 0-based
---@field name_row integer 0-based
---@field name_column integer 0-based

local FUNCTION_NAMES = '(function_declaration (simple_identifier) @name)'
local FILE_HEADERS = '[(package_header) (file_annotation)] @header'
local ANNOTATIONS = '(annotation) @annotation'
local ANNOTATION_CLASSES = '((class_modifier) @modifier (#eq? @modifier "annotation"))'

local CLASS_NODES = { class_declaration = true, object_declaration = true, companion_object = true }

local function text_of(buf)
  return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
end

local function parse(text)
  -- The grammar fails on `@Composable (() -> Unit)?` and then finds no functions in the rest of the file.
  -- Kotlin allows no space before the arguments of an annotation, so after a space the `(` starts a type.
  local function hide(annotation, rest)
    return (' '):rep(#annotation) .. rest
  end
  local parseable = text:gsub('(@Composable)(%()', hide):gsub('(@[%w_.]+)(%s+%()', hide)
  return vim.treesitter.get_string_parser(parseable, 'kotlin'):parse()[1]:root()
end

---@return TSNode[]
local function find_nodes(root, text, query)
  local nodes = {}
  for _, node in vim.treesitter.query.parse('kotlin', query):iter_captures(root, text) do
    table.insert(nodes, node)
  end
  return nodes
end

---@return TSNode[]
local function children_of_type(node, type)
  return vim.tbl_filter(function(child)
    return child:type() == type
  end, node:named_children())
end

---@return string? the name with no package, for example `Preview`
local function annotation_name(annotation, text)
  local call = children_of_type(annotation, 'constructor_invocation')[1]
  local type = children_of_type(call or annotation, 'user_type')[1]
  local identifiers = type and children_of_type(type, 'type_identifier') or {}
  return #identifiers > 0 and vim.treesitter.get_node_text(identifiers[#identifiers], text) or nil
end

local function annotation_names(root, text)
  local names = {}
  for _, annotation in ipairs(find_nodes(root, text, ANNOTATIONS)) do
    local name = annotation_name(annotation, text)
    if name then
      names[name] = true
    end
  end
  return names
end

-- The names of the package and of the class for top-level functions.
local function file_scope(root, text, file)
  local file_name = vim.fn.fnamemodify(file, ':t:r')
  local class = file_name:gsub('[^%w_\128-\255]', '_'):gsub('^%l', string.upper):gsub('^%d', '_%0') .. 'Kt'
  local package = ''
  for _, header in ipairs(find_nodes(root, text, FILE_HEADERS)) do
    if header:type() == 'package_header' then
      local identifier = children_of_type(header, 'identifier')[1]
      package = identifier and vim.treesitter.get_node_text(identifier, text):gsub('[`%s]', '') .. '.' or ''
    else
      class = vim.treesitter.get_node_text(header, text):match 'JvmName%s*%(%s*"([^"]+)"' or class
    end
  end
  return package, class
end

---@return string? the nested class names, for example `Outer$Inner`
local function enclosing_class(node, text)
  local names = {}
  local parent = node:parent()
  while parent do
    if CLASS_NODES[parent:type()] then
      local identifier = children_of_type(parent, 'type_identifier')[1]
      table.insert(names, 1, identifier and vim.treesitter.get_node_text(identifier, text) or 'Companion')
    end
    parent = parent:parent()
  end
  return #names > 0 and table.concat(names, '$') or nil
end

local cache = {} ---@type { buf?: integer, change?: integer, functions?: ComposeFunction[] }

---@return ComposeFunction[] all functions, in the order of the file
function M.functions(buf)
  local change = vim.api.nvim_buf_get_changedtick(buf)
  if cache.buf == buf and cache.change == change then
    return cache.functions
  end
  local text = text_of(buf)
  local root = parse(text)
  local package, file_class = file_scope(root, text, vim.api.nvim_buf_get_name(buf))
  local functions = vim.tbl_map(function(name)
    local first_row, _, last_row = name:parent():range()
    local name_row, name_column = name:start()
    local class = enclosing_class(name, text) or file_class
    return {
      fqn = package .. class .. '.' .. vim.treesitter.get_node_text(name, text):gsub('`', ''),
      first_row = first_row,
      last_row = last_row,
      name_row = name_row,
      name_column = name_column,
    }
  end, find_nodes(root, text, FUNCTION_NAMES))
  cache = { buf = buf, change = change, functions = functions }
  return functions
end

---@param names table<string, true>
---@param multipreviews table<string, true>
local function has_preview_annotation(names, multipreviews)
  for name in pairs(names) do
    if multipreviews[name] or (name:find('Preview', 1, true) and name ~= 'PreviewParameter') then
      return true
    end
  end
  return false
end

---@param classes table<string, table<string, true>> the annotations of each annotation class
local function find_multipreviews(classes)
  local multipreviews = {}
  local has_changed = true
  while has_changed do
    has_changed = false
    for name, annotations in pairs(classes) do
      if not multipreviews[name] and has_preview_annotation(annotations, multipreviews) then
        multipreviews[name] = true
        has_changed = true
      end
    end
  end
  return multipreviews
end

---@return table<string, table<string, true>> the annotations of each annotation class in the file
local function read_annotation_classes(file)
  local classes = {}
  local text = vim.fn.filereadable(file) == 1 and table.concat(vim.fn.readfile(file), '\n') or ''
  for _, modifier in ipairs(find_nodes(parse(text), text, ANNOTATION_CLASSES)) do
    local modifiers = modifier:parent()
    local identifier = children_of_type(modifiers:parent(), 'type_identifier')[1]
    if identifier then
      classes[vim.treesitter.get_node_text(identifier, text)] = annotation_names(modifiers, text)
    end
  end
  return classes
end

-- A large repo has over 1000 such files, and the search runs each time a composable file gets the focus.
local class_cache = {} ---@type table<string, { time: string, classes: table<string, table<string, true>> }>

local function annotation_classes(files)
  local classes = {}
  for _, file in ipairs(files) do
    local stat = vim.uv.fs_stat(file)
    local time = stat and ('%d.%d'):format(stat.mtime.sec, stat.mtime.nsec) or ''
    if not class_cache[file] or class_cache[file].time ~= time then
      class_cache[file] = { time = time, classes = read_annotation_classes(file) }
    end
    for name, annotations in pairs(class_cache[file].classes) do
      classes[name] = annotations
    end
  end
  return classes
end

-- Calls `on_found` if the file in `buf` uses previews.
---@param on_found fun()
function M.detect_previews(buf, on_found)
  local text = text_of(buf)
  local names = annotation_names(parse(text), text)
  if has_preview_annotation(names, {}) then
    on_found()
    return
  end
  -- Each preview function is a composable, so other files do not need the slower search.
  if not names.Composable then
    return
  end
  local root = vim.fs.root(buf, '.git') or vim.fs.root(buf, { 'settings.gradle.kts', 'settings.gradle' })
  if not root then
    return
  end
  local command = { 'rg', '--files-with-matches', '--null', '--glob', '*.kt', [[\bannotation\s+class\b]], root }
  require('preview_split').run(command, {}, function(result)
    local classes = annotation_classes(vim.split(result.stdout, '\0', { trimempty = true }))
    if has_preview_annotation(names, find_multipreviews(classes)) then
      on_found()
    end
  end)
end

return M
