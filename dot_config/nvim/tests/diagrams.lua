-- Tests of the Mermaid diagrams in Neovim and in the browser preview, with the real plugin config.
-- They need `diagram-renderer`. Run:
-- nvim --clean --headless -l ~/.config/nvim/tests/diagrams.lua [part of a test name]
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, 'S').source:sub(2))))
local data = vim.fn.stdpath 'data'

local GOOD = { 'flowchart LR', '  one["+ One"] --> two["Two"]' }
-- Mermaid needs more than a second for a class diagram. The name makes it miss the cache.
local SLOW = { 'classDiagram', ('  class Cart%d'):format(vim.uv.hrtime()) }
local BAD = { 'flowchart LR', '  one --> --> two' }

local child, folder

-- Keeps the pictures and errors of the tests out of the cache and the log of the user.
local function renderer_folders()
  return { XDG_CACHE_HOME = folder .. '/cache', XDG_STATE_HOME = folder .. '/state' }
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

local function snacks_pictures()
  return vim.fn.glob(folder .. '/snacks/*.png', false, true)
end

local function preview_text()
  local files = vim.fn.glob(folder .. '/preview/*.md', false, true)
  return files[1] and table.concat(vim.fn.readfile(files[1]), '\n') or ''
end

local function picture_of(diagram, format)
  local result = vim
    .system({ 'diagram-renderer', '--format', format }, {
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
