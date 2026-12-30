--- Follow the markdown link or footnote under the cursor, go to the next link, store and insert
--- links
local AtCursor = require("mdorg.link.at-cursor")
local Config = require("mdorg.link.config")
local Footnotes = require("mdorg.link.footnotes")
local Store = require("mdorg.link.store")

local M = {}

M.follow_footnote = Footnotes.follow
M.footnote = Footnotes.action

M.setup = Config.setup

---@param action fun(): boolean
---@return fun(): boolean # returns false with editing turned off
local function unless_off(action)
	return function()
		return Config.options.editing and action()
	end
end

M.store_link = unless_off(Store.store_link)
M.insert_link = unless_off(Store.insert_link)
M.insert_last_link = unless_off(Store.insert_last_link)
M.remove_link = unless_off(Store.remove_link)
M.create_id = unless_off(Store.create_id)

---@return string?
function M.target_at_cursor()
	local link = AtCursor.get()
	return link and link.target
end

-- goto_definition asks again: it may be a picker, so there's no result to hand over
local function has_definition()
	-- without a client the request would block for the whole timeout
	if #vim.lsp.get_clients({ bufnr = 0, method = "textDocument/definition" }) == 0 then
		return false
	end
	local responses = vim.lsp.buf_request_sync(0, "textDocument/definition", function(client)
		return vim.lsp.util.make_position_params(0, client.offset_encoding)
	end, 1000)
	for _, response in pairs(responses or {}) do
		if response.result and not vim.tbl_isempty(response.result) then
			return true
		end
	end
	return false
end

local function system_open(target)
	local _, err = vim.ui.open(target)
	if err then
		vim.notify(err, vim.log.levels.ERROR, { title = "mdorg" })
	end
end

--- URLs go to the system app, notes to the LSP definition, files it can't resolve are
--- opened by path.
---@return boolean # false when there's no link under the cursor
function M.follow()
	local target = M.target_at_cursor()
	if not target then
		return false
	end
	if AtCursor.is_url(target) then
		system_open(target)
		return true
	end
	if has_definition() then
		Config.options.goto_definition()
		return true
	end

	-- markdown_oxide resolves neither ../ paths nor non-markdown files
	-- TODO: #heading is dropped here, search for it if ../note.md#heading links get common
	local path = vim.uri.decode((target:gsub("#.*", "")))
	local file = vim.fs.normalize(path)
	if not vim.startswith(file, "/") then
		file = vim.fs.normalize(vim.fs.joinpath(vim.fn.expand("%:p:h"), path))
	end
	if path == "" or not vim.uv.fs_stat(file) then
		vim.notify("Link target not found: " .. target, vim.log.levels.WARN, { title = "mdorg" })
	elseif file:match("%.md$") or file:match("%.markdown$") then
		vim.cmd.edit(vim.fn.fnameescape(file))
	else
		system_open(file)
	end
	return true
end

---Go `count` links away, or as far as they go
---@param direction 1|-1
---@param count integer
---@return boolean
local function go_to_link(direction, count)
	local row, col = vim.fn.line(".") - 1, vim.fn.col(".") - 1
	local ahead = vim.tbl_filter(function(start)
		local distance = start[1] ~= row and start[1] - row or start[2] - col
		return distance * direction > 0
	end, AtCursor.link_ranges(0, -1))
	if #ahead == 0 then
		vim.notify("No further link", vim.log.levels.WARN, { title = "mdorg" })
		return true
	end
	count = math.min(count, #ahead)
	local target = ahead[direction == 1 and count or #ahead - count + 1]
	vim.cmd("normal! m'")
	vim.api.nvim_win_set_cursor(0, { target[1] + 1, target[2] })
	vim.cmd("normal! zv")
	return true
end

---Go to the next link (org-next-link)
---@param count? integer default v:count1
---@return boolean
function M.next_link(count)
	return go_to_link(1, count or vim.v.count1)
end

---Go to the previous link (org-previous-link)
---@param count? integer default v:count1
---@return boolean
function M.prev_link(count)
	return go_to_link(-1, count or vim.v.count1)
end

return M
