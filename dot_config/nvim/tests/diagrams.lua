-- Tests of the Mermaid diagrams in Neovim and in the browser preview, with the real plugin config.
-- They use the `diagram-renderer` of the same home folder. Run:
-- nvim --clean --headless -l ~/.config/nvim/tests/diagrams.lua [part of a test name]
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, 'S').source:sub(2))))
local home = vim.fs.dirname(vim.fs.dirname(config))
local data = vim.fn.stdpath 'data'

local GOOD = { 'flowchart LR', '  one["+ One"] --> two["Two"]' }
-- Mermaid, which draws pie charts, is much slower than D2. The name makes it miss the cache.
local SLOW = { 'pie', ('  "Cart%d" : 1'):format(vim.uv.hrtime()) }
local BAD = { 'flowchart LR', '  one --> --> two' }

local DARK = {
  appearance = 'dark',
  palette = {
    background = '#282a36', surface = '#44475a', foreground = '#f8f8f2', comment = '#6272a4', cyan = '#8be9fd', green = '#50fa7b',
    orange = '#ffb86c', pink = '#ff79c6', purple = '#bd93f9', red = '#ff5555', yellow = '#f1fa8c',
  },
}
local LIGHT = {
  appearance = 'light',
  palette = {
    background = '#fffbeb', surface = '#cfcfde', foreground = '#1f1f1f', comment = '#6c664b', cyan = '#036a96', green = '#14710a',
    orange = '#a34d14', pink = '#a3144d', purple = '#644ac9', red = '#cb3a2a', yellow = '#846e15',
  },
}

local child, folder

-- Keeps the tests away from the theme, the cache, and the log of the user.
local function renderer_folders()
  return { HOME = home, XDG_CACHE_HOME = folder .. '/cache', XDG_STATE_HOME = folder .. '/state' }
end

local function lua(code, ...)
  return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... })
end

local function press(keys)
  vim.rpcrequest(child, 'nvim_input', keys)
end

local function wait_for(what, condition)
  if not vim.wait(15000, condition, 50) then
    error(('Timeout: %s. Messages: %s'):format(what, vim.inspect(lua 'return _G.notifications')), 2)
  end
end

local function expect(expected, actual)
  if not vim.deep_equal(expected, actual) then
    error(('Expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

local function notifications()
  return lua 'return _G.notifications'
end

local function fence(diagram)
  return vim.iter({ '# Title', '', '```mermaid', diagram, '```', '', 'end' }):flatten():totable()
end

local function open(diagram)
  local path = folder .. '/note.md'
  vim.fn.writefile(fence(diagram), path)
  vim.rpcrequest(child, 'nvim_command', 'edit ' .. path)
  vim.rpcrequest(child, 'nvim_command', 'setfiletype markdown')
end

local function write_theme(theme)
  vim.fn.mkdir(folder .. '/state/theme', 'p')
  vim.fn.writefile({ vim.json.encode(theme) }, folder .. '/state/theme/active.json')
end

local function switch_theme(theme)
  write_theme(theme)
  lua "vim.cmd.colorscheme 'default'"
end

local function snacks_pictures()
  return vim.fn.glob(folder .. '/snacks/*.png', false, true)
end

local function preview_text()
  local files = vim.fn.glob(folder .. '/preview/*.md', false, true)
  return files[1] and table.concat(vim.fn.readfile(files[1]), '\n') or ''
end

local function picture_of(diagram, format)
  local result = vim
    .system({ home .. '/.local/bin/diagram-renderer', '--format', format }, {
      stdin = table.concat(diagram, '\n'),
      text = true,
      env = renderer_folders(),
    })
    :wait()
  return vim.fn.readblob(vim.trim(result.stdout))
end

local function start(opts)
  if not (opts and opts.keeps_folder) then
    folder = vim.fn.tempname()
    vim.fn.mkdir(folder .. '/preview', 'p')
    write_theme(DARK)
  end
  child = vim.fn.jobstart({ vim.v.progpath, '--clean', '--embed', '--headless' }, {
    rpc = true,
    env = vim.tbl_extend('error', renderer_folders(), { SNACKS_GHOSTTY = '1' }),
  })
  lua(
    [[
      local config, data, folder = ...
      vim.o.columns, vim.o.lines, vim.o.swapfile = 200, 60, false
      vim.opt.rtp:prepend {
        config, data .. '/lazy/snacks.nvim', data .. '/lazy/mdkite.nvim', data .. '/lazy/kitehost.nvim',
      }
      _G.notifications = {}
      vim.notify = function(message)
        table.insert(_G.notifications, message)
      end
      _G.plugins = {}
      for _, plugin in ipairs(dofile(config .. '/lua/plugins/markdown.lua')) do
        _G.plugins[plugin[1]:match '/(.*)$'] = plugin
      end
      local snacks = _G.plugins['snacks.nvim']
      snacks.config(nil, vim.tbl_deep_extend('force', snacks.opts, { image = { cache = folder .. '/snacks' } }))
      Snacks.image.terminal._terminal = { terminal = 'ghostty' }
    ]],
    config,
    data,
    folder
  )
end

local function start_preview()
  lua(
    [[
      local mdkite = _G.plugins['mdkite.nvim']
      mdkite.config(nil, vim.tbl_extend('force', mdkite.opts, {
        open_browser = false, instance_mode = 'multi', workspace_dir = ..., debounce_ms = 50,
      }))
      require('mdkite').start()
    ]],
    folder .. '/preview'
  )
end

local tests = {
  {
    'shows the picture of diagram-renderer inline',
    function()
      open(GOOD)
      wait_for('picture', function()
        return #snacks_pictures() == 1
      end)
      expect(picture_of(GOOD, 'png'), vim.fn.readblob(snacks_pictures()[1]))
      expect({}, notifications())
    end,
  },
  {
    'draws a picture again that is older than diagram-renderer',
    function()
      open(GOOD)
      wait_for('picture', function()
        return #snacks_pictures() == 1
      end)
      local path = snacks_pictures()[1]
      vim.fn.writefile({ 'old picture' }, path)
      vim.uv.fs_utime(path, 1, 1)
      vim.fn.jobstop(child)
      start { keeps_folder = true }
      open(GOOD)
      wait_for('new picture', function()
        return vim.fn.filereadable(path) == 1 and vim.fn.readblob(path) == picture_of(GOOD, 'png')
      end)
    end,
  },
  {
    'draws again for another window width',
    function()
      local nodes = {}
      for index = 1, 9 do
        nodes[index] = ('n%d["Box %d"]'):format(index, index)
      end
      open { 'flowchart LR', '  ' .. table.concat(nodes, ' --> ') }
      wait_for('wide picture', function()
        return #snacks_pictures() == 1
      end)
      local wide = snacks_pictures()[1]
      lua 'vim.cmd "split | enew | resize 5"'
      vim.wait(1500)
      expect({ wide }, snacks_pictures())
      lua 'vim.cmd "close"'
      lua 'vim.cmd "vsplit | enew | vertical resize 150"'
      wait_for('narrow picture', function()
        return #snacks_pictures() == 2
      end)
      local narrow = vim.tbl_filter(function(path)
        return path ~= wide
      end, snacks_pictures())[1]
      local function is_wide(path)
        local header = vim.fn.readblob(path):sub(1, 24)
        return header:sub(17, 20) > header:sub(21, 24)
      end
      expect({ true, false }, { is_wide(wide), is_wide(narrow) })
    end,
  },
  {
    'draws the buffer and the browser preview again after a switch of the theme',
    function()
      open(GOOD)
      start_preview()
      wait_for('dark pictures', function()
        return #snacks_pictures() == 1 and preview_text():find(DARK.palette.purple, 1, true) ~= nil
      end)
      local dark = snacks_pictures()[1]
      switch_theme(LIGHT)
      wait_for('light pictures', function()
        return #snacks_pictures() == 2 and preview_text():find(LIGHT.palette.purple, 1, true) ~= nil
      end)
      expect(nil, preview_text():find(DARK.palette.purple, 1, true))
      local light = vim.tbl_filter(function(path)
        return path ~= dark
      end, snacks_pictures())[1]
      expect(picture_of(GOOD, 'png'), vim.fn.readblob(light))
      switch_theme(DARK)
      wait_for('dark preview', function()
        return preview_text():find(DARK.palette.purple, 1, true) ~= nil
      end)
      expect(2, #snacks_pictures())
      expect({}, notifications())
    end,
  },
  {
    'draws waiting pictures in the theme of their name after a switch',
    function()
      local lines = {}
      for index = 1, 6 do
        vim.list_extend(lines, { '```mermaid', 'pie', ('  "Part%d" : 1'):format(index), '```', '' })
      end
      vim.fn.writefile(lines, folder .. '/note.md')
      vim.rpcrequest(child, 'nvim_command', 'edit ' .. folder .. '/note.md')
      vim.rpcrequest(child, 'nvim_command', 'setfiletype markdown')
      wait_for('first picture', function()
        return #snacks_pictures() > 0
      end)
      switch_theme(LIGHT)
      wait_for('all pictures', function()
        return #snacks_pictures() == 12
      end)
      local counts = {}
      for _, path in ipairs(snacks_pictures()) do
        local id = vim.fs.basename(path):match '%-(%x+)%-%d+x%d+%-content'
        local color = vim.system({ 'magick', path, '-format', '%[hex:u.p{0,0}]', 'info:' }):wait().stdout:sub(1, 6)
        local key = id .. color
        counts[key] = (counts[key] or 0) + 1
      end
      expect({ 6, 6 }, vim.tbl_values(counts))
    end,
  },
  {
    'leaves the page of another Neovim, and a closed preview, after a switch',
    function()
      open(GOOD)
      start_preview()
      wait_for('picture', function()
        return preview_text():find('d2-svg', 1, true) ~= nil
      end)
      local page = vim.fn.glob(folder .. '/preview/*.md')
      local own = vim.fn.readfile(page, 'b')
      vim.fn.writefile({ 'other document' }, page)
      switch_theme(LIGHT)
      vim.wait(2000)
      expect('other document', preview_text())
      vim.fn.writefile(own, page, 'b')
      lua "require('mdkite').stop()"
      switch_theme(DARK)
      switch_theme(LIGHT)
      vim.wait(2000)
      expect(nil, preview_text():find(LIGHT.palette.purple, 1, true))
    end,
  },
  {
    'keeps the last picture in the preview when the next one fails',
    function()
      open(GOOD)
      start_preview()
      wait_for('picture', function()
        return preview_text():find('d2-svg', 1, true) ~= nil
      end)
      vim.fn.writefile({ '{}' }, folder .. '/state/theme/active.json')
      lua "vim.cmd.colorscheme 'default'"
      wait_for('message', function()
        return #notifications() > 0
      end)
      vim.wait(500)
      expect(true, preview_text():find('d2-svg', 1, true) ~= nil)
    end,
  },
  {
    'ignores a color scheme when no diagram is open, also without a theme file',
    function()
      vim.fn.delete(folder .. '/state/theme/active.json')
      vim.fn.writefile({ '# Title' }, folder .. '/note.md')
      vim.rpcrequest(child, 'nvim_command', 'edit ' .. folder .. '/note.md')
      vim.rpcrequest(child, 'nvim_command', 'setfiletype markdown')
      lua "vim.cmd.colorscheme 'default'"
      vim.wait(500)
      expect({}, notifications())
    end,
  },
  {
    'shows the reason when nothing can draw a diagram',
    function()
      open(BAD)
      wait_for('message', function()
        return #notifications() == 1
      end)
      expect('D2 failed: cannot translate line 2', notifications()[1]:match 'D2 failed: cannot translate line %d')
      expect('Mermaid failed: Parse error on line 2', notifications()[1]:match 'Mermaid failed: Parse error on line %d')
    end,
  },
  {
    'waits for the end of typing before it shows a reason',
    function()
      open(GOOD)
      wait_for('picture', function()
        return #snacks_pictures() == 1
      end)
      press '4GA --><Esc>A --> x'
      vim.wait(3000)
      expect({}, notifications())
      press '<Esc>'
      wait_for('message', function()
        return #notifications() == 1
      end)
    end,
  },
  {
    'puts the picture of diagram-renderer in the browser preview',
    function()
      open(GOOD)
      start_preview()
      wait_for('picture', function()
        return preview_text():find('d2-svg', 1, true) ~= nil
      end)
      expect(nil, preview_text():find('```mermaid', 1, true))
    end,
  },
  {
    'keeps the line numbers and the text around diagrams, and diagrams in other fences',
    function()
      local nested = { '````markdown', '```mermaid', GOOD, '```', '````' }
      local lines = vim.iter({ fence(GOOD), fence(GOOD), nested }):flatten(math.huge):totable()
      open(GOOD)
      lua('vim.api.nvim_buf_set_lines(0, 0, -1, false, ...)', lines)
      start_preview()
      wait_for('picture', function()
        return preview_text():find('d2-svg', 1, true) ~= nil
      end)
      local page = vim.split(preview_text(), '\n')
      expect(#lines, #page)
      for _, index in ipairs { 3, 11 } do
        expect('<div class="mermaid-block', page[index]:sub(1, 25))
        expect({ '', '', '', '', 'end' }, vim.list_slice(page, index + 1, index + 5))
      end
      expect(vim.list_slice(lines, 17), vim.list_slice(page, 17))
    end,
  },
  {
    'accepts input while the renderer draws',
    function()
      open(SLOW)
      start_preview()
      press 'Gotyped<Esc>'
      local first = lua [[return vim.api.nvim_buf_get_lines(0, -2, -1, false)[1] ]]
      expect({ 'typed', nil }, { first, preview_text():find('<svg', 1, true) })
      wait_for('picture and the new text', function()
        local page = preview_text()
        return page:find('<svg', 1, true) ~= nil and page:find('\ntyped', 1, true) ~= nil
      end)
    end,
  },
  {
    'leaves a diagram that nothing can draw to the browser, and shows the reason once',
    function()
      open(BAD)
      start_preview()
      wait_for('message', function()
        return #notifications() > 0
      end)
      press 'Goanother line<Esc>'
      wait_for('second page', function()
        return preview_text():find 'another line' ~= nil
      end)
      vim.wait(500)
      expect(true, preview_text():find('```mermaid', 1, true) ~= nil)
      expect(1, #vim.tbl_filter(function(message)
        return message:find 'Mermaid failed' ~= nil
      end, notifications()))
    end,
  },
}

local failed_count = 0
for _, test in ipairs(tests) do
  local name, body = unpack(test)
  if name:find(arg[1] or '', 1, true) then
    start()
    local ok, err = pcall(body)
    local messages = ok and lua "return vim.fn.execute 'messages'" or ''
    if messages:match 'Error' then
      ok, err = false, messages
    end
    vim.fn.jobstop(child)
    failed_count = failed_count + (ok and 0 or 1)
    print(('%s %s%s'):format(ok and 'ok  ' or 'FAIL', name, ok and '' or '\n' .. err))
  end
end
os.exit(failed_count == 0 and 0 or 1)
