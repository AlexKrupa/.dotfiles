-- Draws the Mermaid diagrams of snacks.image and mdkite with ~/.local/bin/diagram-renderer, and
-- shows the reason when nothing can draw one.
local M = {}

local RENDERER = vim.env.HOME .. '/.local/bin/diagram-renderer'
local STATE = vim.env.XDG_STATE_HOME
local THEME_FILE = (STATE and STATE ~= '' and STATE or vim.env.HOME .. '/.local/state') .. '/theme/active.json'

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

-- Empty for a missing file, because the renderer reports it.
local function read_theme()
  local ok, content = pcall(vim.fn.readblob, THEME_FILE)
  return ok and content or ''
end

-- The theme can change before the renderer starts, so it gets the theme that the picture is for.
local function theme_arguments(theme)
  return theme == '' and {} or { '--theme', theme }
end

local function renderer_time()
  local files = vim.fn.glob(vim.env.HOME .. '/.local/share/diagram-renderer/*', false, true)
  local newest = vim.fn.getftime(RENDERER)
  for _, file in ipairs(files) do
    newest = math.max(newest, vim.fn.getftime(file))
  end
  return newest
end

-- snacks keeps a picture as long as the diagram text, the theme, and the available size stay
-- the same.
local function delete_old_pictures()
  local newest = renderer_time()
  for _, file in ipairs(vim.fn.glob(Snacks.image.config.cache .. '/*.chart.*png*', false, true)) do
    if vim.fn.getftime(file) < newest then
      vim.fn.delete(file)
    end
  end
end

-- The themes in the names of the pictures, by id.
local themes = {}

-- snacks makes one picture for each file name, so the name has the theme and the available size. The
-- height is the one of the editor, because snacks limits pictures to it.
local function set_picture_name(image, context)
  local columns = vim.o.columns
  for _, window in ipairs(vim.fn.win_findbuf(context.buf)) do
    local info = vim.fn.getwininfo(window)[1]
    columns = math.min(columns, info.width - info.textoff)
  end
  local id = vim.fn.sha256(image.content):sub(1, 8)
  local theme = read_theme()
  local theme_id = vim.fn.sha256(theme):sub(1, 8)
  themes[theme_id] = theme
  image.content_id = ('%s-%s-%dx%d'):format(id, theme_id, math.max(columns, 1), vim.o.lines)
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
      local theme_id, columns, rows = table.concat(opts.args, ' '):match '%-(%x+)%-(%d+)x(%d+)%-content%.'
      if columns then
        local options = vim.list_extend({ '--columns', columns, '--rows', rows }, theme_arguments(themes[theme_id]))
        opts.args = vim.list_extend(options, opts.args)
      end
    end
    return new(opts)
  end

  require('snacks.image.doc').transforms.mermaid = set_picture_name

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
  vim.api.nvim_create_autocmd({ 'VimResized', 'WinResized', 'ColorScheme' }, { group = group, callback = update_pictures })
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

-- The pictures of the diagrams in the page, by source: `{ svg, theme }`. Without `svg`, nothing can
-- draw the diagram.
local pictures = {}
local page
local is_drawing = false

local function draw(source, theme, on_done)
  local function finish(result)
    if result.code == 0 then
      pictures[source] = { svg = vim.fn.readblob(vim.trim(result.stdout)), theme = theme }
      forget()
    else
      -- After a switch, the picture in the colors of the last theme is better than none.
      pictures[source] = { svg = (pictures[source] or {}).svg, theme = theme }
      report(result.stderr)
    end
    on_done()
  end
  local command = vim.list_extend({ RENDERER, '--format', 'svg' }, theme_arguments(theme))
  local options = { stdin = source, text = true }
  local is_started, err = pcall(vim.system, command, options, vim.schedule_wrap(finish))
  if not is_started then
    finish { code = 1, stderr = err }
  end
end

-- Also returns the source of the first diagram that is not drawn yet in this theme. Until then, the
-- page keeps the picture in the colors of the last theme. The line count stays the same, because the
-- page scrolls by line numbers. The blank lines also end the HTML block.
local function with_pictures(text, theme)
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
        local picture = pictures[source]
        known[source] = picture
        if picture and picture.svg then
          lines[first] = html_block(source, picture.svg, first - 1)
          for blank = first + 1, index do
            lines[blank] = ''
          end
        end
        if not picture or picture.theme ~= theme then
          missing = missing or source
        end
      end
      fence = nil
    end
  end
  pictures = known
  return table.concat(lines, '\n'), missing
end

-- All Neovims share one page, so another one can show its document there. Until the first write of
-- a new text, the page still has an older one.
local function is_page_ours()
  if not page then
    return false
  end
  local ok, content = pcall(vim.fn.readblob, page.path)
  return not page.written or (ok and content == page.written)
end

-- Drawing takes up to a few seconds, so it runs in the background, one diagram at a time.
local function update_page()
  local theme = read_theme()
  local text, missing = with_pictures(page.text, theme)
  -- While the user types in a diagram, the page keeps the last picture until the next one is ready.
  if not missing or not is_typing() then
    page.write(page.path, text)
    page.written = text
  end
  if missing and not is_drawing then
    is_drawing = true
    draw(missing, theme, function()
      is_drawing = false
      if is_page_ours() then
        update_page()
      end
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
  vim.api.nvim_create_autocmd('ColorScheme', {
    group = vim.api.nvim_create_augroup('diagrams_preview', {}),
    callback = function()
      if is_page_ours() then
        update_page()
      end
    end,
  })
  local mdkite = require 'mdkite'
  local stop = mdkite.stop
  function mdkite.stop()
    page = nil
    return stop()
  end
end

return M
