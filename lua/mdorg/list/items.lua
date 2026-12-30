-- List items out of the markdown treesitter tree. Positions come from the tree, text from the
-- buffer: it may have been edited since it was parsed.
local Config = require("mdorg.list.config")
local Region = require("mdorg.region")

local M = {}

function M.get_line(row)
	return vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1] or ""
end

--- Blank lines may still carry block quote markers
function M.is_blank(line)
	return line:match("^[%s>]*$") ~= nil
end

---@param node? TSNode
---@param node_types string[]
---@return TSNode? closest node of one of the types, may be `node` itself
function M.closest(node, node_types)
	while node and not vim.tbl_contains(node_types, node:type()) do
		node = node:parent()
	end
	return node
end

---@param row integer 0-based; an empty item there is found also where the parser doesn't see one
---@return TSNode? root nil without the markdown parser
---@return string line the row as parsed, without trailing spaces
function M.parse_with_item(row)
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return nil, ""
	end
	local line = M.get_line(row):gsub("%s+$", "")
	if line:match("^[%s>]*[-*+]$") or line:match("^[%s>]*%d+[.)]$") then
		-- right under text an empty item isn't parsed as one: parse a copy with it filled in
		line = line .. " x"
		local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
		lines[row + 1] = line
		parser = vim.treesitter.get_string_parser(table.concat(lines, "\n") .. "\n", "markdown")
	end
	return parser:parse()[1]:root(), line
end

---@return TSNode? innermost list item owning the cursor line
function M.item_at_cursor()
	local row = vim.fn.line(".") - 1
	local root, line = M.parse_with_item(row)
	return root and M.closest(M.node_at_end(root, row, line), { "list_item" })
end

---Innermost node at the end of a line: its start may still belong to a parent item
---@param root TSNode
---@param row integer 0-based
---@param line string without trailing spaces
---@return TSNode?
function M.node_at_end(root, row, line)
	local col = math.max(#line - 1, 0)
	return root:named_descendant_for_range(row, col, row, col)
end

---@return integer row, integer col of the item's marker
function M.marker_position(item)
	local row, col = item:start()
	-- the first item of an indented list starts before its indent
	return row, col + #M.get_line(row):sub(col + 1):match("^%s*")
end

---@param item TSNode
---@return integer # display column of the marker, unlike marker_position's bytes
function M.marker_column(item)
	local row, col = M.marker_position(item)
	return Region.columns(M.get_line(row):sub(1, col))
end

---@class mdorg.ItemLine
---@field marker string bullet, or number with its delimiter
---@field digits? string nil for bullets
---@field delimiter string the marker without the number
---@field spacing string
---@field content string checkbox included
---@field box string checkbox with the spaces after it, "" without one
---@field state? mdorg.CheckboxState nil without a checkbox

---@param content string text of an item
---@return string box checkbox with the spaces after it, "" without one
---@return mdorg.CheckboxState? state nil without a checkbox
function M.parse_box(content)
	-- NOTE: %f[%s%z] is a space or the end of the line
	local box, char = content:match("^(%[([^%[%]]+)%]%f[%s%z]%s*)")
	local state = char and Config.state_of(char)
	return state and box or "", state
end

--- First line of an item as it is now: edits don't update it
---@param item TSNode
---@return mdorg.ItemLine
function M.parse_item(item)
	local row, col = M.marker_position(item)
	local digits, delimiter, spacing, content = M.get_line(row):sub(col + 1):match("^(%d*)([-*+.)])(%s*)(.*)$")
	local box, state = M.parse_box(content)
	return {
		box = box,
		state = state,
		marker = digits .. delimiter,
		digits = digits ~= "" and digits or nil,
		delimiter = delimiter,
		spacing = spacing,
		content = content,
	}
end

---@param item TSNode
---@return integer row
---@return integer col of the item's content: its checkbox, if any, or text
function M.content_position(item)
	local row, col = M.marker_position(item)
	local line = M.parse_item(item)
	return row, col + #line.marker + #line.spacing
end

---@param item TSNode
---@return integer first 0-based row
---@return integer last 0-based row past the item, without its trailing blank lines
function M.item_rows(item)
	local first, last = item:start(), item:end_()
	while last - 1 > first and M.is_blank(M.get_line(last - 1)) do
		last = last - 1
	end
	return first, last
end

---Children of a type. What follows a heading in an item or a block quote is wrapped in a section:
---those count as children too.
---@param node TSNode
---@param node_type string
---@return TSNode[]
function M.children_of_type(node, node_type)
	local children = {}
	for child in node:iter_children() do
		if child:type() == node_type then
			children[#children + 1] = child
		elseif child:type() == "section" then
			vim.list_extend(children, M.children_of_type(child, node_type))
		end
	end
	return children
end

---@return TSNode[] siblings the item included
---@return integer index of the item
function M.siblings_of(item)
	local siblings = M.children_of_type(item:parent(), "list_item")
	for index, sibling in ipairs(siblings) do
		if sibling:equal(item) then
			return siblings, index
		end
	end
	error("list item is missing from its own list")
end

---Whether the item's line starts with the marker of another item (`- - a`)
---@param item TSNode
---@return boolean
function M.shares_line(item)
	local row, col = M.marker_position(item)
	return M.get_line(row):sub(1, col):match("[^%s>]") ~= nil
end

---@param node TSNode list item or block quote
---@return TSNode[] items one level below, of all its lists
function M.children_of(node)
	local children = {}
	for _, list in ipairs(M.children_of_type(node, "list")) do
		vim.list_extend(children, M.children_of_type(list, "list_item"))
	end
	return children
end

---Headings that structure the document around a row, in order: up to the first one below it.
---Sections that end above the row are left out, except for the closest.
---@param node TSNode document or section
---@param row integer 0-based
---@param headings TSNode[] filled in
local function collect_headings(node, row, headings)
	for child in node:iter_children() do
		local next_sibling = child:next_sibling()
		local type = child:type()
		if type == "atx_heading" or type == "setext_heading" then
			headings[#headings + 1] = child
		elseif type == "section" and not (next_sibling and next_sibling:start() <= row) then
			collect_headings(child, row, headings)
		end
		if headings[1] and headings[#headings]:start() > row then
			return
		end
	end
end

---The part of the buffer between two headings; ones in items or block quotes don't count
---@param root TSNode
---@param row integer 0-based
---@return integer first 0-based
---@return integer last 0-based, exclusive
---@return boolean on_heading
function M.section_rows(root, row)
	local headings = {}
	collect_headings(root, row, headings)
	local first, last, on_heading = 0, vim.api.nvim_buf_line_count(0), false
	for _, heading in ipairs(headings) do
		local start_row, _, end_row, end_col = heading:range()
		if start_row > row then
			last = start_row
			break
		end
		first = start_row
		on_heading = row < end_row or (row == end_row and end_col > 0)
	end
	return first, last, on_heading
end

---Nodes of a type starting in the rows, in document order
---@param root TSNode
---@param pattern string query
---@param first integer 0-based
---@param last integer 0-based, exclusive
---@return TSNode[]
function M.nodes_in_rows(root, pattern, first, last)
	local nodes = {}
	local query = vim.treesitter.query.parse("markdown", pattern)
	for _, node in query:iter_captures(root, 0, first, last) do
		local row = node:start()
		if row >= first and row < last then
			nodes[#nodes + 1] = node
		end
	end
	return nodes
end

---@param item TSNode
---@return TSNode? item it's nested in; a block quote in between separates them
function M.parent_item(item)
	local container = M.closest(item:parent():parent(), { "list_item", "block_quote" })
	return container and container:type() == "list_item" and container or nil
end

---@param item TSNode
---@return TSNode list the item is in, at any depth
function M.outermost_list(item)
	local parent = M.parent_item(item)
	return parent and M.outermost_list(parent) or assert(item:parent())
end

--- Change the indent of rows first..last (exclusive) by `amount` columns, at the byte `col`
function M.shift_rows(first, last, col, amount)
	for row = first, last - 1 do
		local line = M.get_line(row)
		local spaces = line:sub(col + 1):match("^%s*")
		-- lazy continuation lines have no indent to change, but may have spaces in their text at `col`
		if not M.is_blank(line) and spaces ~= "" and M.is_blank(line:sub(1, col)) then
			local indent = Region.shift_indent(spaces, amount, Region.columns(line:sub(1, col)))
			vim.api.nvim_buf_set_text(0, row, col, row, col + #spaces, { indent })
		end
	end
end

return M
