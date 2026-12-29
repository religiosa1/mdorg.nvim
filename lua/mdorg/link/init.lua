--- Follow the markdown link or footnote under the cursor, go to the next link
local Footnotes = require("mdorg.link.footnotes")

local M = {}

M.follow_footnote = Footnotes.follow
M.footnote = Footnotes.action

---@class mdorg.LinkConfig
---@field goto_definition? fun() opens a note the LSP can resolve, e.g. with a picker

---@type mdorg.LinkConfig
M.defaults = {
	goto_definition = function()
		vim.lsp.buf.definition()
	end,
}

local options = M.defaults

---@param opts? mdorg.LinkConfig
function M.setup(opts)
	options = vim.tbl_extend("force", M.defaults, opts or {})
end

---@return string? target of the [[target|alias]] under the cursor
local function wiki_target()
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	local line, init = vim.api.nvim_get_current_line(), 1
	while true do
		local first, last, target = line:find("%[%[([^%[%]]+)%]%]", init)
		if not first or first > col + 1 then
			return nil
		end
		if col + 1 <= last then
			-- treesitter has no wiki links and sees [[x]] as [x] in brackets; in code it sees no link at all
			local node = vim.treesitter.get_node({ pos = { row - 1, first }, ignore_injections = false })
			local is_link = node and node:type() == "shortcut_link"
			return is_link and vim.trim((target:gsub("\\?|.*", ""))) or nil
		end
		init = last + 1
	end
end

---@return string? target of the [text](target) or <url> under the cursor
local function inline_target()
	local node = vim.treesitter.get_node({ ignore_injections = false })
	while node do
		if node:type() == "uri_autolink" then
			return (vim.treesitter.get_node_text(node, 0):gsub("^<(.*)>$", "%1"))
		end
		if node:type() == "inline_link" then
			for child in node:iter_children() do
				if child:type() == "link_destination" then
					return (vim.treesitter.get_node_text(child, 0):gsub("^<(.*)>$", "%1"))
				end
			end
			return nil
		end
		node = node:parent()
	end
end

---@return string?
function M.target_at_cursor()
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return nil
	end
	local row = vim.fn.line(".") - 1
	parser:parse({ row, row + 1 }) -- get_node doesn't parse, and links live in an injected tree
	return wiki_target() or inline_target()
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
	if target:match("^%a[%w+.-]+:") then
		system_open(target)
		return true
	end
	if has_definition() then
		options.goto_definition()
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
	elseif file:match("%.md$") then
		vim.cmd.edit(vim.fn.fnameescape(file))
	else
		system_open(file)
	end
	return true
end

---@param node TSNode of the inline tree
---@return integer[]? position 0-based row and column, nil when it's not a link
local function link_start(node)
	local row, col, _, end_col = node:range()
	local line = vim.fn.getline(row + 1)
	if node:type() ~= "shortcut_link" then
		-- `[^1][^2]` are two footnotes
		return line:sub(col + 1, col + 2) ~= "[^" and { row, col } or nil
	end
	-- `[[note]]` is `[note]` in brackets
	local is_wiki_link = line:sub(col, col) == "[" and line:sub(end_col + 1, end_col + 1) == "]"
	return is_wiki_link and { row, col - 1 } or nil
end

---@return integer[][] 0-based rows and columns, in order
local function link_starts()
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return {}
	end
	parser:parse(true) -- links live in injected trees
	local inline = parser:children().markdown_inline
	local query = vim.treesitter.query.parse(
		"markdown_inline",
		[[[(inline_link) (full_reference_link) (collapsed_reference_link) (shortcut_link)
			(uri_autolink) (email_autolink)] @link]]
	)
	local starts = {}
	for _, tree in pairs(inline and inline:trees() or {}) do
		for _, node in query:iter_captures(tree:root(), 0) do
			starts[#starts + 1] = link_start(node)
		end
	end
	table.sort(starts, function(a, b)
		return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
	end)
	return starts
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
	end, link_starts())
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
