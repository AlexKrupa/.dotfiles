-- Shows PNG files in the terminal with the placeholders of the kitty graphics protocol:
-- https://sw.kovidgoyal.net/kitty/graphics-protocol/#unicode-placeholders
-- A snacks placement cannot be used: it resets the scroll position, and it hides in an inactive tab.
local M = {}

---@class TerminalImage
---@field id integer
---@field width integer in pixels
---@field height integer in pixels
---@field path string
---@field size? string The size in cells while the image is in the terminal

local PLACEHOLDER = vim.fn.nr2char(0x10EEEE)
local CHUNK_BYTES = 4096
-- snacks makes IDs from the same process bits and counts up from 0, so these count down.
local MAX_INDEX = 0x3FFF
local MIN_INDEX = 0x2000

-- The protocol has one combining character for each row and column number.
local NUMBER_CODES = [[
  0305 030D 030E 0310 0312 033D 033E 033F 0346 034A 034B 034C 0350 0351 0352 0357 035B 0363 0364 0365 0366 0367 0368 0369 036A 036B
  036C 036D 036E 036F 0483 0484 0485 0486 0487 0592 0593 0594 0595 0597 0598 0599 059C 059D 059E 059F 05A0 05A1 05A8 05A9 05AB 05AC
  05AF 05C4 0610 0611 0612 0613 0614 0615 0616 0617 0657 0658 0659 065A 065B 065D 065E 06D6 06D7 06D8 06D9 06DA 06DB 06DC 06DF 06E0
  06E1 06E2 06E4 06E7 06E8 06EB 06EC 0730 0732 0733 0735 0736 073A 073D 073F 0740 0741 0743 0745 0747 0749 074A 07EB 07EC 07ED 07EE
  07EF 07F0 07F1 07F3 0816 0817 0818 0819 081B 081C 081D 081E 081F 0820 0821 0822 0823 0825 0826 0827 0829 082A 082B 082C 082D 0951
  0953 0954 0F82 0F83 0F86 0F87 135D 135E 135F 17DD 193A 1A17 1A75 1A76 1A77 1A78 1A79 1A7A 1A7B 1A7C 1B6B 1B6D 1B6E 1B6F 1B70 1B71
  1B72 1B73 1CD0 1CD1 1CD2 1CDA 1CDB 1CE0 1DC0 1DC1 1DC3 1DC4 1DC5 1DC6 1DC7 1DC8 1DC9 1DCB 1DCC 1DD1 1DD2 1DD3 1DD4 1DD5 1DD6 1DD7
  1DD8 1DD9 1DDA 1DDB 1DDC 1DDD 1DDE 1DDF 1DE0 1DE1 1DE2 1DE3 1DE4 1DE5 1DE6 1DFE 20D0 20D1 20D4 20D5 20D6 20D7 20DB 20DC 20E1 20E7
  20E9 20F0 2CEF 2CF0 2CF1 2DE0 2DE1 2DE2 2DE3 2DE4 2DE5 2DE6 2DE7 2DE8 2DE9 2DEA 2DEB 2DEC 2DED 2DEE 2DEF 2DF0 2DF1 2DF2 2DF3 2DF4
  2DF5 2DF6 2DF7 2DF8 2DF9 2DFA 2DFB 2DFC 2DFD 2DFE 2DFF A66F A67C A67D A6F0 A6F1 A8E0 A8E1 A8E2 A8E3 A8E4 A8E5 A8E6 A8E7 A8E8 A8E9
  A8EA A8EB A8EC A8ED A8EE A8EF A8F0 A8F1 AAB0 AAB2 AAB3 AAB7 AAB8 AABE AABF AAC1 FE20 FE21 FE22 FE23 FE24 FE25 FE26 10A0F 10A38 1D185
  1D186 1D187 1D188 1D189 1D1AA 1D1AB 1D1AC 1D1AD 1D242 1D243 1D244
]]

local numbers = {} ---@type string[]
for code in NUMBER_CODES:gmatch '%x+' do
  table.insert(numbers, vim.fn.nr2char(tonumber(code, 16)))
end

-- The largest row and column count of an image.
M.MAX_CELLS = #numbers

local next_index = MAX_INDEX

local function new_id()
  local pid = vim.fn.getpid()
  local process_bits = bit.band(bit.bxor(pid, bit.rshift(pid, 5), bit.rshift(pid, 10)), 0x3FF)
  local id = bit.bor(bit.lshift(process_bits, 14), next_index)
  next_index = next_index > MIN_INDEX and next_index - 1 or MAX_INDEX
  return id
end

local function highlight_of(image)
  return 'ComposePreviewImage' .. image.id
end

---@param path string
---@return TerminalImage
function M.new(path)
  local size = Snacks.image.util.dim(path)
  local image = { id = new_id(), width = size.width, height = size.height, path = path }
  -- The terminal reads the image ID from the text color.
  Snacks.util.set_hl { [highlight_of(image)] = { fg = image.id, bg = 'none', nocombine = true } }
  return image
end

---@param image TerminalImage
local function send(image)
  local terminal = Snacks.image.terminal
  if terminal.env().remote then
    local data = vim.base64.encode(vim.fn.readblob(image.path))
    for first = 1, #data, CHUNK_BYTES do
      local is_last = first + CHUNK_BYTES > #data
      local header = first == 1 and { t = 'd', i = image.id, f = 100 } or {}
      header.m = is_last and 0 or 1
      header.data = data:sub(first, first + CHUNK_BYTES - 1)
      terminal.request(header)
    end
  else
    terminal.request { t = 'f', i = image.id, f = 100, data = vim.base64.encode(image.path) }
  end
end

-- Sends the image to the terminal, which draws it over its placeholders.
---@param image TerminalImage
function M.show(image, column_count, row_count)
  local size = column_count .. 'x' .. row_count
  if image.size == size then
    return
  end
  if not image.size then
    send(image)
  end
  Snacks.image.terminal.request { a = 'p', U = 1, i = image.id, C = 1, c = column_count, r = row_count }
  image.size = size
end

-- Removes the image from the memory of the terminal.
---@param image TerminalImage
function M.hide(image)
  if image.size then
    Snacks.image.terminal.request { a = 'd', d = 'I', i = image.id }
    image.size = nil
  end
end

---@param image TerminalImage
---@return [string, string][] placeholders The virtual text of each row
function M.placeholders(image, column_count, row_count)
  local rows = {}
  for row = 1, row_count do
    local cells = {}
    for column = 1, column_count do
      table.insert(cells, PLACEHOLDER .. numbers[row] .. numbers[column])
    end
    table.insert(rows, { table.concat(cells), highlight_of(image) })
  end
  return rows
end

return M
