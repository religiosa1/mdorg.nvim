-- Links as they are in the text: under the cursor, or all of them
local M = {}

---@class mdorg.Link
---@field target? string as written, without the <>; nil for `[text]()`
---@field text? string nil without a description
---@field title? string of an inline link, with its quotes
---@field is_wiki? boolean
---@field is_other? boolean an image, a reference link or an email: only the range is known
---@field range integer[] 0-based, end exclusive

---@param target string
---@return boolean
function M.is_url(target)
	return target:match("^%a[%w+.-]+:") ~= nil
end

---@return mdorg.Link?
local function wiki_link()
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	local line, init = vim.api.nvim_get_current_line(), 1
	while true do
		local first, last, content = line:find("%[%[([^%[%]]+)%]%]", init)
		if not first or first > col + 1 then
			return nil
		end
		if col + 1 <= last then
			-- treesitter has no wiki links and sees [[x]] as [x] in brackets; in code it sees no link at all
			local node = vim.treesitter.get_node({ pos = { row - 1, first }, lang = "markdown", ignore_injections = false })
			if not node or node:type() ~= "shortcut_link" then
				return nil
			end
			local target, text = content:match("^(.-)\\?|(.*)$")
			return {
				target = vim.trim(target or content),
				is_wiki = true,
				text = text,
				range = { row - 1, first - 1, row - 1, last },
			}
		end
		init = last + 1
	end
end

---@param node TSNode
---@return string
local function unbracketed(node)
	return (vim.treesitter.get_node_text(node, 0):gsub("^<(.*)>$", "%1"))
end

local other_types = {
	image = true,
	full_reference_link = true,
	collapsed_reference_link = true,
	email_autolink = true,
}

---@return mdorg.Link? [text](target) or <url>, also around an image; else one of the other types
local function inline_link()
	local node = vim.treesitter.get_node({ lang = "markdown", ignore_injections = false })
	local other
	while node do
		if node:type() == "uri_autolink" then
			return { target = unbracketed(node), range = { node:range() } }
		end
		if node:type() == "inline_link" then
			local link = { range = { node:range() } }
			for child in node:iter_children() do
				if child:type() == "link_destination" then
					link.target = unbracketed(child)
				elseif child:type() == "link_text" then
					link.text = vim.treesitter.get_node_text(child, 0):gsub("%s*\n[%s>]*", " ")
				elseif child:type() == "link_title" then
					link.title = vim.treesitter.get_node_text(child, 0)
				end
			end
			return link
		end
		if other_types[node:type()] then
			other = { is_other = true, range = { node:range() } }
		end
		node = node:parent()
	end
	return other
end

---@return mdorg.Link?
function M.get()
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return nil
	end
	local row = vim.fn.line(".") - 1
	parser:parse({ row, row + 1 }) -- get_node doesn't parse, and links live in an injected tree
	return wiki_link() or inline_link()
end

---@param node TSNode of the inline tree
---@return integer[]? range 0-based, end exclusive; nil when it's not a link
local function link_range(node)
	local row, col, end_row, end_col = node:range()
	local line = vim.fn.getline(row + 1)
	if node:type() ~= "shortcut_link" then
		-- `[^1][^2]` are two footnotes
		return line:sub(col + 1, col + 2) ~= "[^" and { row, col, end_row, end_col } or nil
	end
	-- `[[note]]` is `[note]` in brackets
	local is_wiki_link = line:sub(col, col) == "[" and line:sub(end_col + 1, end_col + 1) == "]"
	return is_wiki_link and { row, col - 1, end_row, end_col + 1 } or nil
end

---@param first integer 0-based row
---@param last integer 0-based row, exclusive; -1 for the end of the buffer
---@return integer[][] ranges of links in the rows, in order: 0-based, end exclusive
function M.link_ranges(first, last)
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return {}
	end
	parser:parse(last == -1 or { first, last }) -- links live in injected trees
	local inline = parser:children().markdown_inline
	local query = vim.treesitter.query.parse(
		"markdown_inline",
		[[[(inline_link) (full_reference_link) (collapsed_reference_link) (shortcut_link)
			(uri_autolink) (email_autolink)] @link]]
	)
	local ranges = {}
	for _, tree in pairs(inline and inline:trees() or {}) do
		for _, node in query:iter_captures(tree:root(), 0, first, last) do
			ranges[#ranges + 1] = link_range(node)
		end
	end
	table.sort(ranges, function(a, b)
		return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
	end)
	return ranges
end

---@param row integer 0-based
---@return boolean
function M.is_in_table(row)
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	local col = #vim.fn.getline(row + 1):match("^%s*")
	local node = parser and parser:parse()[1]:root():named_descendant_for_range(row, col, row, col)
	while node and node:type() ~= "pipe_table" do
		node = node:parent()
	end
	return node ~= nil
end

return M
