-- Block elements as textobjects: paragraphs, headings, code blocks and other leaf blocks.
local Region = require("mdorg.region")

local M = {}

local block_types = {
	paragraph = true,
	atx_heading = true,
	setext_heading = true,
	fenced_code_block = true,
	indented_code_block = true,
	html_block = true,
	thematic_break = true,
	link_reference_definition = true,
}

---@return TSNode?
local function block_at_cursor()
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return nil
	end
	-- end of the line: its start may still belong to a parent block
	local row = vim.fn.line(".") - 1
	local col = math.max(#vim.api.nvim_get_current_line():gsub("%s+$", "") - 1, 0)
	local node = parser:parse()[1]:root():named_descendant_for_range(row, col, row, col)
	while node and not block_types[node:type()] do
		node = node:parent()
	end
	-- setext titles are paragraphs too
	local parent = node and node:parent()
	return parent and parent:type() == "setext_heading" and parent or node
end

---@param node TSNode
---@return integer first 1-based
---@return integer last 1-based, inclusive
local function line_range(node)
	local start_row, _, end_row, end_col = node:range()
	-- usually ends on the following line, at its start or past its indent and quote markers
	local ends_before = end_row > start_row and vim.fn.getline(end_row + 1):sub(1, end_col):match("^[%s>]*$")
	local last = ends_before and end_row or end_row + 1
	return start_row + 1, Region.without_blank_end(start_row + 1, last)
end

---@param node TSNode
---@param first integer
---@param last integer
---@return mdorg.Region?
local function heading_text(node, first, last)
	local content = node:field("heading_content")[1]
	if not content then
		local line = vim.fn.getline(first)
		-- `#` alone has no place for the text yet
		return line:match("%s$") and { from = { line = first, col = #line + 1 }, vis_mode = "v" } or nil
	end
	local start_row, start_col, end_row, end_col = content:range()
	if node:type() == "setext_heading" then
		end_row, end_col = last - 2, #vim.fn.getline(last - 1)
	else
		-- without a closing sequence
		local text = vim.fn.getline(first):sub(start_col + 1, end_col):gsub("%s+#+%s*$", ""):gsub("%s+$", "")
		end_col = start_col + #text
	end
	return {
		from = { line = start_row + 1, col = start_col + 1 },
		to = { line = end_row + 1, col = end_col },
		vis_mode = "v",
	}
end

---@param node TSNode
---@param first integer
---@param last integer
---@return mdorg.Region?
local function code_lines(node, first, last)
	for child in node:iter_children() do
		if child:type() == "fenced_code_block_delimiter" and child:start() + 1 > first then
			last = child:start()
		end
	end
	return first + 1 <= last and Region.linewise(first + 1, last) or nil
end

---Block under the cursor, at most one. "a" takes the blank lines below it; "i" is a
---heading's text and the lines between code fences, for others the block. Text after a
---list marker is taken without the marker.
---@param _ "block" the only kind there is
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
function M.regions(_, ai_type)
	local node = block_at_cursor()
	if not node then
		return {}
	end
	local type = node:type()
	local first, last = line_range(node)
	if ai_type == "i" and type:match("_heading$") then
		return { heading_text(node, first, last) }
	elseif ai_type == "i" and type == "fenced_code_block" then
		return { code_lines(node, first, last) }
	end

	local _, start_col = node:start()
	if type == "paragraph" and vim.fn.getline(first):sub(1, start_col):match("[^%s>]") then
		return {
			{
				from = { line = first, col = start_col + 1 },
				to = { line = last, col = #vim.fn.getline(last) },
				vis_mode = "v",
			},
		}
	end
	return { Region.linewise(first, ai_type == "a" and Region.with_blank_below(last) or last) }
end

---Visually select the block under the cursor, for `x` and `o` mappings
---@param kind "block"
---@param ai_type mdorg.TextobjectType
---@return boolean # false when there's none
function M.select_textobject(kind, ai_type)
	return Region.select(M.regions(kind, ai_type))
end

---Same textobject as a mini.ai spec
---@param kind "block"
function M.mini_ai_spec(kind)
	return Region.mini_ai_spec(function(ai_type)
		return M.regions(kind, ai_type)
	end)
end

return M
