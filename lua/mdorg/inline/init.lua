-- Inline markup as textobjects: links, images, code spans, bold, italic, strikethrough.
local Region = require("mdorg.region")

local M = {}

local emphasis_types = { emphasis = true, strong_emphasis = true, strikethrough = true, code_span = true }
-- node type -> child with the text of the link
local link_types = {
	inline_link = "link_text",
	full_reference_link = "link_text",
	collapsed_reference_link = "link_text",
	image = "image_description",
}

---@param node TSNode
---@param type string
---@return TSNode?
local function find_child(node, type)
	for child in node:iter_children() do
		if child:type() == type then
			return child
		end
	end
end

---Range between the delimiters: 0-based, end exclusive
---@param node TSNode
---@return integer, integer, integer, integer
local function between_delimiters(node)
	-- `~~a~~` is parsed as one strikethrough right in another
	local nested = node:type() == "strikethrough" and find_child(node, "strikethrough")
	if nested then
		return between_delimiters(nested)
	end
	local start_row, start_col, end_row, end_col = node:range()
	local delimiters = {}
	for child in node:iter_children() do
		if child:type():match("_delimiter$") then
			delimiters[#delimiters + 1] = { child:range() }
		end
	end
	for _, range in ipairs(delimiters) do
		if range[1] == start_row and range[2] == start_col then
			start_row, start_col = range[3], range[4]
		end
	end
	for i = #delimiters, 1, -1 do
		local range = delimiters[i]
		if range[3] == end_row and range[4] == end_col then
			end_row, end_col = range[1], range[2]
		end
	end
	return start_row, start_col, end_row, end_col
end

---@return integer[]? around 0-based, end exclusive
---@return integer[]? inner
local function markup_ranges(node)
	local type = node:type()
	local around = { node:range() }
	if emphasis_types[type] then
		local parent = node:parent()
		if type == "strikethrough" and parent and parent:type() == type then
			return nil
		end
		return around, { between_delimiters(node) }
	elseif link_types[type] then
		local text, bracket = find_child(node, link_types[type]), find_child(node, "[")
		if not text and bracket then -- `[](url)`
			local _, _, row, col = bracket:range()
			return around, { row, col, row, col }
		end
		return around, text and { text:range() } or around
	elseif type == "uri_autolink" or type == "email_autolink" then
		return around, { around[1], around[2] + 1, around[3], around[4] - 1 }
	elseif type == "shortcut_link" then
		-- `[[note]]` is `[note]` in brackets; on its own that's just text, or a `[ ]`
		local row, start_col, _, end_col = node:range()
		local line = vim.fn.getline(row + 1)
		if line:sub(start_col, start_col) ~= "[" or line:sub(end_col + 1, end_col + 1) ~= "]" then
			return nil
		end
		local alias = line:sub(start_col + 2, end_col - 1):match("^.*|()")
		return { row, start_col - 1, row, end_col + 1 }, { row, start_col + (alias or 1), row, end_col - 1 }
	end
end

---@param range integer[] 0-based, end exclusive
---@return mdorg.Region
local function to_region(range)
	local from = { line = range[1] + 1, col = range[2] + 1 }
	local is_empty = range[1] == range[3] and range[2] >= range[4]
	return { from = from, to = not is_empty and { line = range[3] + 1, col = range[4] } or nil, vis_mode = "v" }
end

---Markup around the cursor, innermost first. "a" takes the delimiters and the spaces after
---them, like org's objects and `aw`; "i" the text inside, for a link its description.
---@param _ "markup" the only kind there is
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
function M.regions(_, ai_type)
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return {}
	end
	-- get_node doesn't parse, and inline markup lives in an injected tree
	local row = vim.fn.line(".") - 1
	parser:parse({ row, row + 1 })
	local regions = {}
	local node = vim.treesitter.get_node({ ignore_injections = false })
	while node do
		local around, inner = markup_ranges(node)
		if around and inner then
			if ai_type == "a" then
				local rest = vim.fn.getline(around[3] + 1):sub(around[4] + 1)
				around[4] = around[4] + #rest:match("^[ \t]*")
			end
			regions[#regions + 1] = to_region(ai_type == "a" and around or inner)
		end
		node = node:parent()
	end
	return regions
end

---Visually select the markup under the cursor, for `x` and `o` mappings. A count, or
---repeating it in visual mode, selects the enclosing ones.
---@param kind "markup"
---@param ai_type mdorg.TextobjectType
---@return boolean # false when there's none
function M.select_textobject(kind, ai_type)
	return Region.select(M.regions(kind, ai_type))
end

---Same textobject as a mini.ai spec
---@param kind "markup"
function M.mini_ai_spec(kind)
	return Region.mini_ai_spec(function(ai_type)
		return M.regions(kind, ai_type)
	end)
end

return M
