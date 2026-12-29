-- Block elements as textobjects: paragraphs, headings, code blocks and other leaf blocks;
-- wrapping lines in a code block.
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

---@param lnum integer 1-based
---@return TSNode?
local function node_at(lnum)
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return nil
	end
	-- end of the line: its start may still belong to a parent block
	local row = lnum - 1
	local col = math.max(#vim.fn.getline(lnum):gsub("%s+$", "") - 1, 0)
	return parser:parse()[1]:root():named_descendant_for_range(row, col, row, col)
end

---@param lnum integer 1-based
---@return TSNode?
local function block_at(lnum)
	local node = node_at(lnum)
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
		return line:match("%s$") and Region.charwise(first, #line + 1, first, #line) or nil
	end
	local start_row, start_col, end_row, end_col = content:range()
	if node:type() == "setext_heading" then
		end_row, end_col = last - 2, #vim.fn.getline(last - 1)
	else
		-- without a closing sequence
		local text = vim.fn.getline(first):sub(start_col + 1, end_col):gsub("%s+#+%s*$", ""):gsub("%s+$", "")
		end_col = start_col + #text
	end
	return Region.charwise(start_row + 1, start_col + 1, end_row + 1, end_col)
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
	local node = block_at(vim.fn.line("."))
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
		return { Region.charwise(first, start_col + 1, last, #vim.fn.getline(last)) }
	end
	return { Region.linewise(first, ai_type == "a" and Region.with_blank_below(last) or last) }
end

---Indent and quote markers all the lines start with
---@param lines string[]
---@return string
local function common_prefix(lines)
	local prefix
	for _, line in ipairs(lines) do
		if not line:match("^[%s>]*$") then
			local own = line:match("^[%s>]*")
			prefix = prefix or own
			while not vim.startswith(own, prefix) do
				prefix = prefix:sub(1, -2)
			end
		end
	end
	return prefix or lines[1]
end

---Whether a fenced code block goes on outside the lines
---@param block? TSNode
---@param first integer 1-based
---@param last integer
---@return boolean
local function is_split(block, first, last)
	if not block or block:type() ~= "fenced_code_block" then
		return false
	end
	local block_first, block_last = line_range(block)
	return block_first < first or block_last > last
end

---What comes before the text of the innermost list item or block quote a line is in
---@param lnum integer 1-based
---@return string # spaces and quote markers, "" outside of them
local function container_indent(lnum)
	local node = node_at(lnum)
	while node and node:type() ~= "list_item" and node:type() ~= "block_quote" do
		node = node:parent()
	end
	if not node then
		return ""
	end
	for child in node:iter_children() do
		if child:named() and not child:type():match("_marker") then
			local row, col = child:start()
			return (vim.fn.getline(row + 1):sub(1, col):gsub("[^>%s]", " "))
		end
	end
	return ""
end

---Put the selected lines, or the cursor line, between code fences and start insert mode at the
---opening one, to type the language. On a blank line that's an empty block.
---@return boolean # false inside a code block, or with a part of one selected
function M.wrap_in_code_block()
	local first, last = Region.selected_lines()
	local block = block_at(first)
	if is_split(block, first, last) or is_split(block_at(last), first, last) then
		return false
	end

	local lines = vim.api.nvim_buf_get_lines(0, first - 1, last, false)
	local indent = common_prefix(lines)
	local container = container_indent(first)
	if block and block:type() == "indented_code_block" then
		indent = container
		local quote = container:match("^.*>%s?") or ""
		for i, line in ipairs(lines) do
			local spaces = line:match("^%s*", #quote + 1)
			local shifted = Region.shift_indent(spaces, -4, Region.columns(quote))
			lines[i] = line:sub(1, #quote) .. shifted .. line:sub(#quote + #spaces + 1)
		end
	elseif Region.columns(indent) > Region.columns(container) + 3 then
		-- too deep for a fence
		indent = container
	end
	local longest = 2
	for ticks in table.concat(lines, "\n"):gmatch("`+") do
		longest = math.max(longest, #ticks)
	end
	local fence = indent .. ("`"):rep(longest + 1)
	table.insert(lines, 1, fence)
	table.insert(lines, fence)

	Region.end_visual()
	vim.api.nvim_buf_set_lines(0, first - 1, last, false, lines)
	vim.api.nvim_win_set_cursor(0, { first, 0 })
	vim.cmd.startinsert({ bang = true })
	return true
end

M.select_textobject, M.mini_ai_spec = Region.textobject_functions(M.regions)

return M
