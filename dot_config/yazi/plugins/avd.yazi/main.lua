--- @since 26.9.1
-- Shows Android vector drawables as images, and other XML as highlighted text.

local M = {}

local set_image = ya.sync(function(state, url) state.image = url end)

---@param path string
---@return string?
local function root_element(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local text = file:read(16384) or ""
	file:close()

	local position = 1
	while true do
		position = text:find("%S", position) or #text + 1
		local rest = text:sub(position, position + 3)
		local closing = rest == "<!--" and "-->" or rest:match("^<%?") and "?>" or rest:match("^<!") and ">"
		if not closing then
			return text:match("^<([%w_:.-]+)", position)
		end
		local _, last = text:find(closing, position, true)
		if not last then
			return nil
		end
		position = last + 1
	end
end

---@param path string
---@param cache Url
---@return boolean
local function convert(path, cache)
	local avd2svg = Command("avd2svg"):arg(path):stdout(Command.PIPED):spawn()
	if not avd2svg then
		return false
	end

	-- Yazi stops the conversion when the cursor moves, which can leave a part of an image.
	local partial = Url(tostring(cache) .. ".part")
	local status = Command("resvg")
		:arg({ "-w", rt.preview.max_width, "-h", rt.preview.max_height, "-", tostring(partial) })
		:stdin(avd2svg:take_stdout())
		:status()
	return status ~= nil and status.success and fs.rename(partial, cache) ~= nil
end

function M:peek(job)
	local start, path, cache = os.clock(), tostring(job.file.path), ya.file_cache { file = job.file, skip = 0 }
	local root = root_element(path)
	local is_vector = root == "vector" or root == "animated-vector"
	-- An image from an earlier peek can have old colors, because they come from other files.
	if not is_vector or not cache or not convert(path, cache) then
		set_image(nil)
		return require("code"):peek(job)
	end

	set_image(tostring(job.file.url))
	ya.sleep(math.max(0, rt.preview.image_delay / 1000 + start - os.clock()))

	local _, err = ya.image_show(cache, job.area)
	ya.preview_widget(job, err)
end

function M:seek(job)
	if self.image ~= tostring(job.file.url) then
		require("code"):seek(job)
	end
end

return M
