-- Renders Compose previews to PNG files with the `android` command. One build runs at a time.
local M = {}

---@class ComposeProject
---@field root string The folder of the Gradle build
---@field module string The Gradle path, for example `:core:ui`

---@class ComposeImage
---@field label string The preview name. Empty if the preview has none.
---@field path? string
---@field issue? string Why there is no image

---@class ComposeGroup
---@field fqn string
---@field images ComposeImage[]

---@class ComposeResult
---@field errors? string[] Set if the build failed. Then there are no groups and no folder.
---@field groups? ComposeGroup[]
---@field folder? string The caller deletes it

---@class ComposeRequest
---@field project ComposeProject
---@field get_fqns fun(): string[] The functions to look for, in display order
---@field on_done fun(result: ComposeResult)

local queue = {} ---@type ComposeRequest[]
local current ---@type ComposeRequest?
local cancelled = false
local process ---@type vim.SystemObj? The command that runs
local variants = {} ---@type table<string, string> keyed by the module folder

---@return ComposeProject?
function M.find_project(file)
  local root = vim.fs.root(file, { 'settings.gradle.kts', 'settings.gradle' })
  local module_folder = root and vim.fs.root(file, function(name)
    return name:match '%.gradle$' ~= nil or name:match '%.gradle%.kts$' ~= nil
  end)
  if not module_folder then
    return nil
  end
  local path = module_folder == root and '' or vim.fs.relpath(root, module_folder)
  return { root = root, module = ':' .. path:gsub('/', ':') }
end

---@param stderr string
---@param fallback string
local function build_errors(stderr, fallback)
  local errors, seen = {}, {}
  for line in stderr:gmatch '[^\r\n]+' do
    local message = line:match '^e: (.+)'
    if message then
      local path, row, rest = message:match '^file://(.-):(%d+):%d+:? (.+)'
      message = path and ('%s:%s: %s'):format(vim.fs.basename(path), row, rest) or message
      if not seen[message] then
        seen[message] = true
        table.insert(errors, message)
      end
    end
  end
  if #errors > 0 then
    return errors
  end
  local reason = stderr:match '%* What went wrong:\n(.-)\n%s*\n' or stderr:match '%S' and stderr or fallback
  return vim.split(vim.trim(reason), '\n')
end

---@param request ComposeRequest
---@param on_success fun(output: table)
---@param on_failure fun(errors: string[])
local function run_android(request, subcommand, arguments, on_success, on_failure)
  local project = request.project
  local key = project.root .. project.module
  local reference = project.module .. (variants[key] and '@' .. variants[key] or '')
  local command = vim.list_extend({ 'android', 'preview', subcommand, reference, '--format=json' }, arguments)
  process = require('preview_split').run(command, { cwd = project.root, text = true }, function(result)
    process = nil
    local is_json, output = pcall(vim.json.decode, result.stdout, { luanil = { object = true, array = true } })
    output = is_json and type(output) == 'table' and output or {}
    -- With a broken preview, the command fails but still prints the results.
    if output.success or #(output.results or {}) > 0 then
      on_success(output)
      return
    end
    local names = not variants[key] and result.stderr:match 'Available variants: ([^\n]+)' or ''
    for name in names:gmatch '[%w_]+' do
      if name:match 'Debug$' then
        variants[key] = name
        run_android(request, subcommand, arguments, on_success, on_failure)
        return
      end
    end
    on_failure(build_errors(result.stderr, output.globalError or 'android preview failed with no message'))
  end)
end

-- The CLI has no field for the preview name in its results. The ID ends with the name and up to two hashes.
---@param names table<string, true>
local function label_of(result, names)
  local suffix = result.previewId:sub(#result.methodFqn + 1)
  for name in pairs(names) do
    local rest = vim.startswith(suffix, '_' .. name) and suffix:sub(#name + 2)
    if rest and (rest == '' or rest:match '^_%x%x%x%x%x%x%x%x$' or rest:match '^_%x%x%x%x%x%x%x%x_%x%x%x%x%x%x%x%x$') then
      return name
    end
  end
end

local function issue_of(result)
  for _, issue in ipairs(result.issues or {}) do
    if issue.severity == 'ERROR' then
      -- The message has no exception name, and without it some messages are not clear.
      local exception = (issue.stackTrace or ''):match '^[%w_.$]*%.([%w_$]+)'
      if not exception then
        return issue.message or 'The preview failed with no message'
      end
      return table.concat({ exception, issue.message }, ': ')
    end
  end
  return not result.imagePath and 'The preview has no image' or nil
end

---@param results table[] the results of one function
---@param names table<string, true>
---@return ComposeImage[]
local function to_images(results, names)
  local images, unnamed = {}, {}
  local lost_names = vim.deepcopy(names)
  for _, result in ipairs(results) do
    local label = label_of(result, names)
    local image = { label = label or '', path = result.imagePath, issue = issue_of(result) }
    table.insert(images, image)
    if label then
      lost_names[label] = nil
    else
      table.insert(unnamed, image)
    end
  end
  -- An ID does not contain a name with `/`, `:`, `?`, or `*`.
  local lost_name = next(lost_names)
  if #unnamed == 1 and lost_name and not next(lost_names, lost_name) then
    unnamed[1].label = lost_name
  end
  return images
end

local start_next

---@param result ComposeResult
local function finish(result)
  local request, is_cancelled = current, cancelled
  current, cancelled = nil, false
  if not is_cancelled then
    request.on_done(result)
  elseif result.folder then
    vim.fn.delete(result.folder, 'rf')
  end
  start_next()
end

---@param request ComposeRequest
local function render(request, previews)
  local names = {} ---@type table<string, table<string, true>> keyed by function
  for _, preview in ipairs(previews) do
    names[preview.methodFqn] = names[preview.methodFqn] or {}
    if (preview.name or '') ~= '' then
      names[preview.methodFqn][preview.name] = true
    end
  end
  local fqns, arguments = {}, {}
  for _, fqn in ipairs(request.get_fqns()) do
    if names[fqn] and not vim.tbl_contains(fqns, fqn) then
      table.insert(fqns, fqn)
      table.insert(arguments, '--fqn=' .. fqn)
    end
  end
  if #fqns == 0 then
    finish { groups = {} }
    return
  end

  -- A new folder, because the old images are still on the screen.
  local folder = vim.fn.tempname()
  vim.list_extend(arguments, { '--daemon', '--output=' .. folder })
  run_android(request, 'render', arguments, function(output)
    local groups = {}
    for _, fqn in ipairs(fqns) do
      local results = vim.tbl_filter(function(result)
        return result.methodFqn == fqn
      end, output.results or {})
      table.insert(groups, { fqn = fqn, images = to_images(results, names[fqn]) })
    end
    finish { groups = groups, folder = folder }
  end, function(errors)
    vim.fn.delete(folder, 'rf')
    finish { errors = errors }
  end)
end

function start_next()
  if current or #queue == 0 then
    return
  end
  local request = table.remove(queue, 1)
  current = request
  run_android(request, 'list', {}, function(output)
    if cancelled then
      finish {}
    else
      render(request, output.previews or {})
    end
  end, function(errors)
    finish { errors = errors }
  end)
end

-- Renders after the current build. Does nothing if the request already waits.
---@param request ComposeRequest
function M.enqueue(request)
  if not M.is_waiting(request) then
    table.insert(queue, request)
    start_next()
  end
end

---@param request ComposeRequest
function M.is_waiting(request)
  return vim.tbl_contains(queue, request)
end

-- Prevents all later calls of `on_done`. A build that runs is not stopped.
---@param request ComposeRequest
function M.cancel(request)
  queue = vim.tbl_filter(function(other)
    return other ~= request
  end, queue)
  cancelled = cancelled or current == request
end

vim.api.nvim_create_autocmd('VimLeavePre', {
  desc = 'Stop the build, which writes images after Neovim deletes its temporary folder',
  group = vim.api.nvim_create_augroup('compose-preview-renderer', { clear = true }),
  callback = function()
    if process then
      process:kill 'sigterm'
    end
  end,
})

return M
