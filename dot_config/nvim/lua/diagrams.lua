-- Draws the Mermaid diagrams of snacks.image and mdkite with ~/.local/bin/diagram-renderer, and
-- shows the reason when nothing can draw one.
local M = {}

local RENDERER = vim.env.HOME .. '/.local/bin/diagram-renderer'

local pending, shown

local function is_typing()
  return vim.api.nvim_get_mode().mode:match '^[iR]' ~= nil
end

local function show_pending()
  if pending and pending ~= shown then
    shown = pending
    vim.notify(pending, vim.log.levels.ERROR)
  end
  pending = nil
end

local function forget()
  pending, shown = nil, nil
end

local function report(reason)
  pending = vim.trim(reason)
  -- A half-typed diagram fails on each key.
  if not is_typing() then
    show_pending()
  end
end

local function renderer_time()
  local files = vim.fn.glob(vim.env.HOME .. '/.local/share/diagram-renderer/*', false, true)
  local newest = vim.fn.getftime(RENDERER)
  for _, file in ipairs(files) do
    newest = math.max(newest, vim.fn.getftime(file))
  end
  return newest
end

-- snacks keeps a picture as long as the diagram text stays the same.
local function delete_old_pictures()
  local newest = renderer_time()
  for _, file in ipairs(vim.fn.glob(Snacks.image.config.cache .. '/*.chart.*png*', false, true)) do
    if vim.fn.getftime(file) < newest then
      vim.fn.delete(file)
    end
  end
end

-- Puts the size of the smallest window with the diagram in the file name. snacks makes one picture
-- for each file, so another window size gets another picture.
local function add_window_size(image, context)
  local columns, rows = vim.o.columns, vim.o.lines
  for _, window in ipairs(vim.fn.win_findbuf(context.buf)) do
    local info = vim.fn.getwininfo(window)[1]
    columns, rows = math.min(columns, info.width - info.textoff), math.min(rows, info.height)
  end
  local id = vim.fn.sha256(image.content):sub(1, 8)
  image.content_id = ('%s-%dx%d'):format(id, math.max(columns, 1), math.max(rows, 1))
end

local function update_pictures()
  for _, window in ipairs(vim.api.nvim_list_wins()) do
    local buffer = vim.api.nvim_win_get_buf(window)
    if vim.b[buffer].snacks_image_attached and Snacks.image.terminal.env().placeholders then
      vim.api.nvim_exec_autocmds('BufWinEnter', { group = 'snacks.image.inline.' .. buffer, buffer = buffer })
    end
  end
end

function M.setup_snacks()
  delete_old_pictures()

  local spawn = require 'snacks.util.spawn'
  local new = spawn.new
  function spawn.new(opts)
    if opts.cmd == 'mmdc' then
      opts.cmd = RENDERER
      local columns, rows = table.concat(opts.args, ' '):match '%-(%d+)x(%d+)%-content%.'
      if columns then
        opts.args = vim.list_extend({ '--columns', columns, '--rows', rows }, opts.args)
      end
    end
    return new(opts)
  end

  require('snacks.image.doc').transforms.mermaid = add_window_size

  local convert_module = require 'snacks.image.convert'
  local convert = convert_module.convert
  function convert_module.convert(opts)
    local on_done = opts.on_done
    function opts.on_done(conversion)
      if vim.endswith(conversion.src, '.mmd') and not conversion.aborted then
        if conversion:error() then
          report(conversion:error())
        else
          forget()
        end
      end
      return on_done and on_done(conversion)
    end
    return convert(opts)
  end
  local group = vim.api.nvim_create_augroup('diagrams', {})
  vim.api.nvim_create_autocmd('InsertLeave', { group = group, callback = show_pending })
  vim.api.nvim_create_autocmd({ 'VimResized', 'WinResized' }, { group = group, callback = update_pictures })
end

local EXPAND_ICON = '<svg width="16" height="16" viewBox="0 0 24 24" fill="none">'
  .. '<path d="M15 3h6v6M9 21H3v-6M21 3l-7 7M3 21l7-7" stroke="currentColor" stroke-width="2"/></svg>'

-- The same HTML as mdkite makes for a diagram, so that its page scripts work.
local function html_block(source, svg, line)
  local id = 'mmd-line-' .. line
  return ('<div class="mermaid-block mermaid-rendered source-line" data-source-line="%d" id="%s" '):format(line, id)
    .. ('data-mermaid-source="%s" data-graph="mermaid" data-prerendered="true">'):format(vim.uri_encode(source, 'rfc2396'))
    .. ('<button class="mermaid-expand-btn" title="Expand diagram" data-expand="%s">%s</button>'):format(id, EXPAND_ICON)
    .. ('<div class="mermaid-svg-wrap">%s</div></div>'):format((svg:gsub('%s*\n%s*', ' ')))
end

-- The pictures of the diagrams in the page, by source. `false`: nothing can draw the diagram.
local pictures = {}
local page
local is_drawing = false

local function draw(source, on_done)
  local function finish(result)
    if result.code == 0 then
      pictures[source] = vim.fn.readblob(vim.trim(result.stdout))
      forget()
    else
      pictures[source] = false
      report(result.stderr)
    end
    on_done()
  end
  local options = { stdin = source, text = true }
  local is_started, err = pcall(vim.system, { RENDERER, '--format', 'svg' }, options, vim.schedule_wrap(finish))
  if not is_started then
    finish { code = 1, stderr = err }
  end
end

-- Also returns the source of the first diagram that is not drawn yet. The line count stays the
-- same, because the page scrolls by line numbers. The blank lines also end the HTML block.
local function with_pictures(text)
  local lines = vim.split(text, '\n')
  local known, missing = {}, nil
  local fence, language, first
  for index, line in ipairs(lines) do
    local marker, info = line:match '^ ? ? ?([`~][`~][`~]+)%s*(.-)%s*$'
    if marker and not fence then
      fence, language, first = marker, info:lower(), index
    elseif marker and info == '' and vim.startswith(marker, fence) then
      if language == 'mermaid' and index > first + 1 then
        local source = table.concat(lines, '\n', first + 1, index - 1)
        local svg = pictures[source]
        known[source] = svg
        if svg then
          lines[first] = html_block(source, svg, first - 1)
          for blank = first + 1, index do
            lines[blank] = ''
          end
        elseif svg == nil then
          missing = missing or source
        end
      end
      fence = nil
    end
  end
  pictures = known
  return table.concat(lines, '\n'), missing
end

-- Drawing takes up to a few seconds, so it runs in the background, one diagram at a time.
local function update_page()
  local text, missing = with_pictures(page.text)
  -- While the user types in a diagram, the page keeps the last picture until the next one is ready.
  if not missing or not is_typing() then
    page.write(page.path, text)
  end
  if missing and not is_drawing then
    is_drawing = true
    draw(missing, function()
      is_drawing = false
      update_page()
    end)
  end
end

-- mdkite can draw diagrams with an external command (`mermaid_renderer = 'rust'`), but then it
-- drops the blank lines after a diagram, and the page shows the Markdown that follows as plain text.
function M.setup_mdkite()
  local util = require 'mdkite.util'
  local write_text = util.write_text
  function util.write_text(path, text)
    if vim.fs.basename(path) ~= require('mdkite').config.content_name then
      return write_text(path, text)
    end
    page = { path = path, text = text, write = write_text }
    update_page()
  end
end

return M
