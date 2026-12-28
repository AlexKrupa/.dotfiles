-- Tests of the Compose and drawable previews, with a fake `android` command. Run:
-- nvim --clean --headless -l ~/.config/nvim/tests/previews.lua [part of a test name]
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, 'S').source:sub(2))))
local data = vim.fn.stdpath 'data'

local BUTTONS = [[
package com.x

@Preview
@Composable
fun First() {
}

fun helper() {
}

@Preview
@Composable
fun Second() {
}
]]

local BUTTON_PREVIEWS = {
  { methodFqn = 'com.x.ButtonsKt.Second', name = 'Dark', suffix = '_Dark_1253e073' },
  { methodFqn = 'com.x.ButtonsKt.Second', name = 'Light', suffix = '_Light_bcb51276' },
  { methodFqn = 'com.x.ButtonsKt.First', suffix = '' },
  { methodFqn = 'com.x.OtherKt.Other', suffix = '' },
}

local child, fake, project

local function lua(code, ...)
  return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... })
end

local function command(text)
  vim.rpcrequest(child, 'nvim_command', text)
end

local function press(keys)
  vim.rpcrequest(child, 'nvim_input', keys)
end

local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  vim.fn.writefile(vim.split(text, '\n'), path)
  return path
end

local function kotlin(name, text)
  return write(project .. '/app/src/main/kotlin/com/x/' .. name, text)
end

local function control(name, text)
  if text then
    write(fake .. '/' .. name, text)
  else
    vim.fn.delete(fake .. '/' .. name)
  end
end

local function calls(subcommand)
  if vim.fn.filereadable(fake .. '/log') == 0 then
    return {}
  end
  return vim.tbl_filter(function(call)
    return call.subcommand == subcommand
  end, vim.tbl_map(vim.json.decode, vim.fn.readfile(fake .. '/log')))
end

---@return { lines: string[], images: table[], top: integer, title: string, position: string }?
local function split()
  local state = lua [[
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.api.nvim_buf_get_name(buf):match '^preview://' then
        local images = {}
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
          local text = mark[4].virt_text and mark[4].virt_text[1]
          if text and text[2]:match '^ComposePreviewImage' then
            local key = #images > 0 and images[#images].highlight == text[2] and #images
            local columns = select(2, text[1]:gsub(vim.fn.nr2char(0x10EEEE), ''))
            table.insert(images, { highlight = text[2], row = mark[2], column = mark[4].virt_text_win_col, columns = columns })
          end
        end
        local position = vim.api.nvim_win_get_position(win)
        return {
          win = win,
          lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false),
          images = images,
          top = vim.fn.getwininfo(win)[1].topline,
          title = vim.wo[win].winbar,
          position = position[1] > 2 and 'below' or 'right',
        }
      end
    end
  ]]
  return state ~= vim.NIL and state or nil
end

local function wait_for(what, condition)
  if not vim.wait(5000, condition, 20) then
    local state = split()
    error(('Timeout: %s. Lines: %s'):format(what, vim.inspect(state and state.lines)), 2)
  end
end

local function wait_for_idle()
  wait_for('the build finishes', function()
    local state = split()
    return state and state.title:match 'Compose previews'
  end)
end

local function expect(expected, actual)
  if not vim.deep_equal(expected, actual) then
    error(('Expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

local function expect_no_split()
  vim.wait(400)
  expect(nil, split())
end

local function image_count()
  local ids = {}
  for _, image in ipairs(split().images) do
    ids[image.highlight] = true
  end
  return vim.tbl_count(ids)
end

local function open_buttons()
  control('previews.json', vim.json.encode(BUTTON_PREVIEWS))
  command('edit ' .. kotlin('Buttons.kt', BUTTONS))
  wait_for_idle()
end

local function cursor_in_code(row)
  press(row .. 'G')
end

local function start(columns)
  local folder = vim.uv.fs_realpath(vim.fn.tempname():match '^(.*)/') .. '/' .. vim.uv.hrtime()
  fake, project = folder .. '/fake', folder .. '/project'
  write(fake .. '/previews.json', '[]')
  vim.uv.fs_symlink(config .. '/tests/fake-android', fake .. '/android')
  write(project .. '/settings.gradle.kts', '')
  write(project .. '/.git/HEAD', '')
  write(project .. '/app/build.gradle.kts', '')
  child = vim.fn.jobstart({ vim.v.progpath, '--clean', '--embed', '--headless' }, {
    rpc = true,
    env = { PATH = fake .. ':' .. vim.env.PATH, FAKE_ANDROID = fake, SNACKS_GHOSTTY = '1' },
  })
  lua(
    [[
      local config, data, columns = ...
      vim.g.mapleader = ' '
      vim.o.columns, vim.o.lines, vim.o.scrolloff, vim.o.swapfile = columns, 60, 10, false
      vim.opt.rtp:prepend { config, data .. '/lazy/snacks.nvim', data .. '/site' }
      require('snacks').setup { image = { enabled = true } }
      Snacks.image.terminal._terminal = { terminal = 'ghostty' }
      -- The images in the memory of the terminal.
      _G.shown = {}
      local request = Snacks.image.terminal.request
      Snacks.image.terminal.request = function(options)
        if options.t or options.d then
          _G.shown[tostring(options.i)] = options.t and true or nil
        end
        return request(options)
      end
      require 'drawable_preview'
      require 'compose_preview'
    ]],
    config,
    data,
    columns or 200
  )
end

local tests = {
  {
    'groups the variants by function in the order of the file',
    function()
      open_buttons()
      local state = split()
      expect('right', state.position)
      expect({ 'First', '', '', '', 'Second', 'Dark        Light', '', '' }, state.lines)
      expect(3, image_count())
      expect(
        { { 1, 0 }, { 2, 0 }, { 6, 0 }, { 6, 12 }, { 7, 0 }, { 7, 12 } },
        vim.tbl_map(function(image)
          return { image.row, image.column }
        end, state.images)
      )
      expect('Buttons.kt', lua "return vim.fn.expand '%:t'")
    end,
  },
  {
    'detects annotations, but not comments, strings, and @PreviewParameter',
    function()
      local day = '@Preview(name = "x")\nannotation class Day\n\n'
      kotlin('Annotations.kt', day .. '@Day\ninternal annotation class DayNight\n\nannotation class Plain')
      local files = {
        { true, '@PreviewLightDark\n@Composable\nfun A() {}' },
        { true, '@androidx.compose.ui.tooling.preview.Preview(\n  name = "a",\n)\n@Composable\nfun A() {}' },
        { true, '@DayNight\n@Composable\nfun A() {}' },
        { false, '@Plain\n@Composable\nfun A(@PreviewParameter(P::class) a: Int) {}' },
        { false, '// @Preview\n/* @DayNight */\n@Composable\nfun A() { val a = "@Preview" }' },
      }
      for index, file in ipairs(files) do
        command('edit ' .. kotlin(('File%d.kt'):format(index), file[2]))
        if file[1] then
          wait_for('split of ' .. file[2], function()
            return split() and split().lines[1] == 'No previews'
          end)
        else
          expect_no_split()
        end
      end
    end,
  },
  {
    'finds functions by their JVM name',
    function()
      control(
        'previews.json',
        vim.json.encode {
          { methodFqn = 'com.x.Renamed.Top', suffix = '' },
          { methodFqn = 'com.x.Outer$Inner.nested name', suffix = '' },
        }
      )
      local nested = 'class Outer {\n  class Inner {\n    @Preview\n    @Composable\n    fun `nested name`() {}\n  }\n}'
      local slot = '@Composable\nfun Slot(icon: @Composable (() -> Unit)? = null) {}\n\n'
        .. 'fun Named(icon: @androidx.compose.runtime.Composable (() -> Unit)?, other: @UiComposable (() -> Unit)?) {}\n\n'
      local code = '@file:JvmName("Renamed")\npackage com.x\n\n@Preview\n@Composable\nfun Top() {}\n\n'
      command('edit ' .. kotlin('Names.kt', code .. slot .. nested))
      wait_for_idle()
      expect({ 'Top', '', '', '', 'nested name', '', '' }, split().lines)
    end,
  },
  {
    'uses names from the list for labels',
    function()
      local fqn = 'com.x.ButtonsKt.First'
      control(
        'previews.json',
        vim.json.encode {
          { methodFqn = fqn, name = 'phone', suffix = '_phone_c38bbb50_1c800803' },
          { methodFqn = fqn, name = 'phone_in_landscape', suffix = '_phone_in_landscape_2c0a6663' },
          { methodFqn = fqn, name = 'deadbeef', suffix = '_deadbeef_383618d3' },
          { methodFqn = fqn, name = 'a/b', suffix = '_1dcaab72' },
        }
      )
      command('edit ' .. kotlin('Buttons.kt', BUTTONS))
      wait_for_idle()
      expect('phone       phone_in_landscape  deadbeef    a/b', split().lines[2])
    end,
  },
  {
    'picks the first debug variant and remembers it',
    function()
      control('variants', 'demoRelease, demoDebug, prodDebug')
      open_buttons()
      command 'write'
      wait_for('second render', function()
        return #calls 'render' == 2
      end)
      expect(
        { ':app', ':app@demoDebug', ':app@demoDebug' },
        vim.tbl_map(function(call)
          return call.reference
        end, calls 'list')
      )
      expect(project, calls('list')[1].cwd)
    end,
  },
  {
    'renders once more after saves during a build, and keeps the old images',
    function()
      open_buttons()
      control('hold', 'all')
      command 'write'
      wait_for('build starts', function()
        return #calls 'list' == 2
      end)
      command 'write'
      command 'write'
      expect('%#DiagnosticWarn#Building...', split().title)
      expect(3, image_count())
      control 'hold'
      wait_for_idle()
      vim.wait(300)
      expect(3, #calls 'list')
      expect(3, #calls 'render')
    end,
  },
  {
    'renders after a save of a source file in the project, and not of other files',
    function()
      open_buttons()
      local before = #calls 'list'
      local outside = write(vim.fs.dirname(project) .. '/Outside.kt', 'fun a() {}')
      for _, file in ipairs { outside, write(project .. '/notes.md', '') } do
        command('split ' .. file .. ' | write | quit')
      end
      vim.wait(300)
      expect(before, #calls 'list')
      command('split ' .. write(project .. '/lib/src/main/res/values/colors.xml', '<resources/>') .. ' | write')
      wait_for('render', function()
        return #calls 'list' == before + 1
      end)
    end,
  },
  {
    'renders after another program changes an open file, and not when a file opens',
    function()
      open_buttons()
      local before = #calls 'list'
      local theme = kotlin('Theme.kt', 'fun a() {}')
      command('split ' .. theme)
      vim.wait(300)
      expect(before, #calls 'list')
      write(theme, 'fun changed() {}')
      command 'checktime'
      wait_for('render', function()
        return #calls 'list' == before + 1
      end)
      expect({ 'fun changed() {}' }, lua 'return vim.api.nvim_buf_get_lines(0, 0, -1, false)')
    end,
  },
  {
    'shows compile errors above the old images until the next good build',
    function()
      open_buttons()
      control('error', "e: file:///a/b/Button.kt:314:12 Syntax error: Expecting ')'.\nw: other\n* What went wrong:\nExecution failed")
      command 'write'
      wait_for('error', function()
        return split().lines[1]:match 'Button'
      end)
      expect("Button.kt:314: Syntax error: Expecting ')'.", split().lines[1])
      expect('First', split().lines[3])
      expect(3, image_count())
      control 'error'
      command 'write'
      wait_for('recovery', function()
        return split().lines[1] == 'First'
      end)
    end,
  },
  {
    'shows the reason of a failure with no compile errors',
    function()
      control('error', 'FAILURE: Build failed\n\n* What went wrong:\nNo module\n> Not found\n\n* Try:\n> Run')
      command('edit ' .. kotlin('Buttons.kt', BUTTONS))
      wait_for_idle()
      expect({ 'No module', '> Not found', '' }, split().lines)
    end,
  },
  {
    'shows an issue in place of its image',
    function()
      local previews = vim.deepcopy(BUTTON_PREVIEWS)
      previews[1].issue = 'Boom'
      previews[2].issue, previews[2].severity = 'Careful', 'WARNING'
      control('previews.json', vim.json.encode(previews))
      command('edit ' .. kotlin('Buttons.kt', BUTTONS))
      wait_for_idle()
      expect({ 'Second', 'Dark                         Light', 'IllegalStateException: Boom', '' }, vim.list_slice(split().lines, 5))
      expect(2, image_count())
    end,
  },
  {
    'shows an issue with no stack trace, and still renders later',
    function()
      local previews = vim.deepcopy(BUTTON_PREVIEWS)
      previews[1].issue, previews[1].no_stack = 'Boom', true
      control('previews.json', vim.json.encode(previews))
      command('edit ' .. kotlin('Buttons.kt', BUTTONS))
      wait_for_idle()
      expect('Boom', split().lines[7])
      control('previews.json', vim.json.encode(BUTTON_PREVIEWS))
      command 'write'
      wait_for('all images', function()
        return image_count() == 3
      end)
    end,
  },
  {
    'keeps the errors in view after a resize',
    function()
      open_buttons()
      cursor_in_code(13)
      wait_for('scroll', function()
        return split().top == 5
      end)
      control('error', 'e: file:///a/b/Button.kt:314:12 Syntax error')
      command 'write'
      wait_for('error', function()
        return split().lines[1]:match 'Button' and split().top == 1
      end)
      lua('vim.api.nvim_win_set_width(..., 60)', split().win)
      vim.wait(300)
      expect(1, split().top)
    end,
  },
  {
    'leaves no images and no files when Neovim exits',
    function()
      open_buttons()
      wait_for('images in the terminal', function()
        return lua 'return vim.tbl_count(_G.shown)' == 3
      end)
      control('hold', 'render')
      command 'write'
      wait_for('render starts', function()
        return #calls 'render' == 2
      end)
      lua(
        [[
        local file = ...
        vim.api.nvim_create_autocmd('VimLeave', {
          callback = function()
            vim.fn.writefile({ tostring(vim.tbl_count(_G.shown)) }, file)
          end,
        })
      ]],
        fake .. '/shown'
      )
      command('split ' .. write(project .. '/a.txt', ''))
      press ':qa<CR>'
      expect(0, vim.fn.jobwait({ child }, 3000)[1])
      expect({ '0' }, vim.fn.readfile(fake .. '/shown'))
      control 'hold'
      vim.wait(500)
      for _, call in ipairs(calls 'render') do
        local output = vim.iter(call.arguments):find(function(argument)
          return vim.startswith(argument, '--output=')
        end)
        expect(0, vim.fn.isdirectory((output:gsub('^--output=', ''))))
      end
    end,
  },
  {
    'scrolls to the function at the cursor, and <CR> goes back to the code',
    function()
      open_buttons()
      expect(1, split().top)
      cursor_in_code(13)
      wait_for('scroll', function()
        return split().top == 5
      end)
      command('call win_gotoid(' .. split().win .. ')')
      press 'gg<CR>'
      wait_for('jump', function()
        return vim.deep_equal({ 5, 4 }, lua 'return vim.api.nvim_win_get_cursor(0)')
      end)
      expect('Buttons.kt', lua "return vim.fn.expand '%:t'")
    end,
  },
  {
    'keeps the scroll position after a render',
    function()
      open_buttons()
      lua('vim.api.nvim_win_call(..., function() vim.fn.winrestview { topline = 6, lnum = 6 } end)', split().win)
      command 'write'
      wait_for('second render', function()
        return #calls 'render' == 2
      end)
      wait_for_idle()
      expect(6, split().top)
    end,
  },
  {
    'toggles, and stays closed after a save and a return to the file',
    function()
      open_buttons()
      press '<Space>zp'
      wait_for('close', function()
        return not split()
      end)
      command 'write'
      command('edit ' .. write(project .. '/a.txt', ''))
      command 'buffer Buttons.kt'
      expect_no_split()
      press '<Space>zp'
      wait_for_idle()
      command('edit ' .. kotlin('Plain.kt', 'fun a() {}'))
      expect_no_split()
      press '<Space>zp'
      wait_for('toggle in a file with no previews', function()
        return split() and split().lines[1] == 'No previews'
      end)
    end,
  },
  {
    'opens below a narrow window and fits images only to the width',
    function()
      local fqn = 'com.x.ButtonsKt.First'
      local previews = { { methodFqn = fqn, name = 'phone', suffix = '_phone_c38bbb50', size = { 1080, 2340 } } }
      control('previews.json', vim.json.encode(previews))
      command('edit ' .. kotlin('Buttons.kt', BUTTONS))
      wait_for_idle()
      expect('below', split().position)
      expect(90, split().images[1].columns)
      -- 90 columns of 9 px for 1080 px, in rows of 18 px.
      expect(math.ceil(2340 * 90 * 9 / 1080 / 18), #split().images)
    end,
    90,
  },
  {
    'fits images to the height of a right split, and again after a resize',
    function()
      local fqn = 'com.x.ButtonsKt.First'
      local previews = {}
      for index = 1, 4 do
        local suffix = ('_p%d_c38bbb5%d'):format(index, index)
        table.insert(previews, { methodFqn = fqn, name = 'p' .. index, suffix = suffix, size = { 1080, 2340 } })
      end
      control('previews.json', vim.json.encode(previews))
      command('edit ' .. kotlin('Buttons.kt', BUTTONS))
      wait_for_idle()
      local height = lua('return vim.fn.getwininfo(...)[1].height', split().win)
      expect(4 * (height - 2), #split().images)
      local before = split().images[1].columns
      lua('vim.api.nvim_win_set_width(..., 30)', split().win)
      wait_for('new layout', function()
        return split().images[1].columns ~= before
      end)
      expect(30, split().images[1].columns)
      expect(1, #calls 'render')
    end,
  },
  {
    'keeps only the visible images in the terminal',
    function()
      local previews = {}
      for index = 1, 4 do
        local suffix = ('_p%d_c38bbb5%d'):format(index, index)
        table.insert(previews, {
          methodFqn = 'com.x.ButtonsKt.First',
          name = 'p' .. index,
          suffix = suffix,
          size = { 1080, 2340 },
        })
      end
      control('previews.json', vim.json.encode(previews))
      command('edit ' .. kotlin('Buttons.kt', BUTTONS))
      wait_for_idle()
      local function shown()
        return vim.tbl_keys(lua 'return _G.shown')
      end
      expect(1, #shown())
      local first = shown()[1]
      command('call win_gotoid(' .. split().win .. ')')
      press 'Gzt'
      wait_for('the last image', function()
        return #shown() == 1 and shown()[1] ~= first
      end)
      command 'tabnew'
      wait_for('no images in a different tab', function()
        return #shown() == 0
      end)
      command 'tabclose'
      wait_for('the image again', function()
        return #shown() > 0
      end)
      press '<Space>zp'
      wait_for('no images after the close', function()
        return #shown() == 0
      end)
    end,
  },
  {
    'closes with the code window, and :q leaves Neovim',
    function()
      open_buttons()
      command('edit ' .. write(project .. '/a.txt', ''))
      expect_no_split()
      command 'buffer Buttons.kt'
      wait_for_idle()
      press ':q<CR>'
      expect(0, vim.fn.jobwait({ child }, 3000)[1])
    end,
  },
  {
    'opens no split in diff mode or without image placeholders',
    function()
      command('edit ' .. write(project .. '/a.txt', ''))
      command('diffsplit ' .. kotlin('Buttons.kt', BUTTONS))
      expect_no_split()
      lua 'Snacks.image.terminal._env = { supported = true, placeholders = false }'
      command 'diffoff! | only'
      command 'edit'
      expect_no_split()
    end,
  },
  {
    'opens with the key while snacks still detects the terminal',
    function()
      command('edit ' .. kotlin('Plain.kt', 'fun a() {}'))
      expect_no_split()
      lua [[
        vim.env.SNACKS_GHOSTTY = nil
        Snacks.image.terminal._env = nil
        Snacks.image.terminal._terminal = { terminal = 'unknown', pending = {} }
      ]]
      press '<Space>zp'
      vim.wait(200)
      lua [[
        local terminal = Snacks.image.terminal._terminal
        local callbacks = terminal.pending
        terminal.terminal, terminal.pending = 'ghostty', nil
        for _, callback in ipairs(callbacks) do
          callback(terminal)
        end
      ]]
      wait_for('split', split)
    end,
  },
  {
    'leaves no drawable files when Neovim exits',
    function()
      local cache = fake .. '/cache'
      lua('Snacks.image.config.cache = ...', cache)
      local svg = '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"><rect width="9" height="9"/></svg>'
      command('edit ' .. write(project .. '/a.svg', svg))
      wait_for('image', function()
        return #vim.fn.glob(cache .. '/*', false, true) > 0
      end)
      command('split ' .. write(project .. '/a.txt', ''))
      press ':qa<CR>'
      expect(0, vim.fn.jobwait({ child }, 3000)[1])
      expect({}, vim.fn.glob(cache .. '/*', false, true))
    end,
  },
  {
    'shows and toggles drawables, and ignores other XML',
    function()
      command('edit ' .. write(project .. '/app/src/main/res/values/a.xml', '<resources/>'))
      expect_no_split()
      local svg = '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"><rect width="9" height="9"/></svg>'
      command('edit ' .. write(project .. '/a.svg', svg))
      local function has_image()
        return split()
          and lua(
            [[
          local buf = vim.api.nvim_win_get_buf(...)
          return #vim.api.nvim_buf_get_extmarks(buf, Snacks.image.placement.ns, 0, -1, {}) > 0
        ]],
            split().win
          )
      end
      wait_for('image', has_image)
      lua "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '<svg' })"
      command 'write'
      wait_for('error', function()
        return split().lines[1] == 'No preview:'
      end)
      lua('vim.api.nvim_buf_set_lines(0, 0, -1, false, { ... })', svg)
      command 'write'
      wait_for('new image', has_image)
      press '<Space>zp'
      wait_for('close', function()
        return not split()
      end)
      command 'write'
      expect_no_split()
      press '<Space>zp'
      wait_for('image after toggle', has_image)
    end,
  },
}

local failed_count = 0
for _, test in ipairs(tests) do
  local name, body, columns = unpack(test)
  if name:find(arg[1] or '', 1, true) then
    start(columns)
    local ok, err = pcall(body)
    local messages = ok and vim.fn.jobwait({ child }, 0)[1] == -1 and lua "return vim.fn.execute 'messages'" or ''
    if messages:match 'Error' then
      ok, err = false, messages
    end
    vim.fn.jobstop(child)
    failed_count = failed_count + (ok and 0 or 1)
    print(('%s %s%s'):format(ok and 'ok  ' or 'FAIL', name, ok and '' or '\n' .. err))
  end
end
os.exit(failed_count == 0 and 0 or 1)
