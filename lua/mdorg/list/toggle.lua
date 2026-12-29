-- Turning text and headings into list items and back, as org-toggle-item.
local Checkbox = require("mdorg.list.checkbox")
local Config = require("mdorg.list.config")
local Items = require("mdorg.list.items")
local Region = require("mdorg.region")

local M = {}

---@param line string
---@return string
local function trim_end(line)
	return (line:gsub("%s+$", ""))
end

---Blank line at `row`, keeping the block quote it's in
---@param row integer 0-based
local function insert_blank(row)
	local quote = trim_end(Items.get_line(row):match("^[%s>]*"))
	vim.api.nvim_buf_set_lines(0, row, row, false, { quote })
end

---@param items TSNode[] in document order
---@param last integer 0-based row past the selection
---@return boolean removed_box
local function items_to_text(items, last)
	local blanks_before = {}
	-- right below text only an item with text, numbered 1 if at all, is an item
	local last_list = Items.outermost_list(items[#items])
	local next_item = Items.nodes_in_rows(last_list, "(list_item) @item", last, last_list:end_() + 1)[1]
	if next_item then
		local line = Items.parse_item(next_item)
		local can_follow_text = line.content ~= "" and (not line.digits or line.digits == "1")
		if not can_follow_text and not Items.is_blank(Items.get_line(next_item:start() - 1)) then
			blanks_before[1] = next_item:start()
		end
	else
		-- and a thematic break is an underline, making the text a heading
		local _, below = Items.item_rows(last_list)
		if Items.get_line(below):match("^[%s>]*%-+%s*$") then
			blanks_before[1] = below
		end
	end
	-- the text would continue the item above
	local first = items[1]:start()
	if first > Items.outermost_list(items[1]):start() and not Items.is_blank(Items.get_line(first - 1)) then
		table.insert(blanks_before, first)
	end

	local removed_box = false
	-- bottom-up, so that the rows and columns still to go stay valid
	for i = #items, 1, -1 do
		local row, col = Items.marker_position(items[i])
		local line = Items.parse_item(items[i])
		local marker_width = #line.marker + #line.spacing
		removed_box = removed_box or line.box ~= ""
		vim.api.nvim_buf_set_text(0, row, col, row, col + marker_width + #line.box, { "" })
		Items.shift_rows(row + 1, items[i]:end_(), col, -marker_width)
	end
	vim.iter(blanks_before):each(insert_blank)
	return removed_box
end

---Keep a text from starting a list, a quote or a heading
---NOTE: subtree.model has the same, modules don't share markdown code
---@param text string
---@return string
local function escape_start(text)
	return (
		text:gsub("^(%d+)([.)])%f[%s%z]", "%1\\%2")
			:gsub("^([-+*])%f[%s%z]", "\\%1")
			:gsub("^(#+)%f[%s]", "\\%1")
			:gsub("^>", "\\>")
	)
end

---Indented code right below text that became an item: it takes a deeper indent to stay code
---@param root TSNode
---@param row integer 0-based row past the text
---@param col integer byte column of the indent
---@param amount integer
local function indent_code_below(root, row, col, amount)
	local line_count = vim.api.nvim_buf_line_count(0)
	while row < line_count and Items.is_blank(Items.get_line(row)) do
		row = row + 1
	end
	if row == line_count then
		return
	end
	local node = Items.node_at_end(root, row, trim_end(Items.get_line(row)))
	local code = Items.closest(node, { "indented_code_block" })
	if code and code:start() == row then
		Items.shift_rows(row, code:end_(), col, amount)
	end
end

---@param node TSNode
---@return integer # 0-based row past the node
local function row_after(node)
	local end_row, end_col = node:end_()
	return end_col > 0 and end_row + 1 or end_row
end

---@param root TSNode
---@param row integer 0-based
---@return integer # row past the top level block at `row`
local function block_end(root, row)
	local containers = { "section", "document" }
	local node = Items.node_at_end(root, row, trim_end(Items.get_line(row)))
	while node and not vim.tbl_contains(containers, node:type()) do
		if vim.tbl_contains(containers, node:parent():type()) then
			return row_after(node)
		end
		node = node:parent()
	end
	return row + 1
end

---@param heading TSNode
---@return integer level
---@return string text
local function parse_heading(heading)
	local level
	for child in heading:iter_children() do
		-- atx_h1_marker or setext_h1_underline
		level = level or tonumber(child:type():match("_h(%d)_"))
	end
	local content = heading:field("heading_content")[1]
	local text = content and vim.treesitter.get_node_text(content, 0):gsub("%s*\n%s*", " ") or ""
	if heading:type() == "atx_heading" then
		text = (" " .. text):gsub("%s#+%s*$", "")
	end
	return level, escape_start(vim.trim(text))
end

---Nested headings make nested items; the text below a heading goes into its item
---@param root TSNode
---@param headings TSNode[] in document order, the first one on the first row
---@param last integer 0-based row past the selection
local function headings_to_items(root, headings, last)
	local first = headings[1]:start()
	-- half a code block in the item would leave its fence outside
	last = math.max(last, block_end(root, last - 1))
	local lines, levels = {}, {}
	local row = first
	local next_index = 1
	while row < last do
		local heading = headings[next_index]
		if heading and heading:start() == row then
			local level, text = parse_heading(heading)
			while levels[1] and levels[#levels] >= level do
				table.remove(levels)
			end
			lines[#lines + 1] = trim_end(("  "):rep(#levels) .. "- " .. text)
			table.insert(levels, level)
			row = row_after(heading)
			next_index = next_index + 1
		else
			local line = Items.get_line(row)
			lines[#lines + 1] = line == "" and "" or ("  "):rep(#levels) .. line
			row = row + 1
		end
	end
	indent_code_below(root, row, 0, 2 * #levels)
	-- a paragraph right below would continue the item
	local below = Items.get_line(row)
	if not Items.is_blank(below) and not below:match("^%s*#") and not below:match("^%s*[-*+]%s") then
		lines[#lines + 1] = ""
	end
	vim.api.nvim_buf_set_lines(0, first, row, false, lines)
end

---@param root TSNode
---@param first integer 0-based
---@param last integer 0-based, exclusive
---@return boolean # false when there's no text
local function text_to_items(root, first, last)
	local rows, paragraphs = {}, {}
	for row = first, last - 1 do
		local line = Items.get_line(row)
		local paragraph = not Items.is_blank(line)
			and Items.closest(Items.node_at_end(root, row, trim_end(line)), { "paragraph" })
		local item = paragraph and Items.closest(paragraph, { "list_item" })
		if paragraph and paragraph:parent():type() ~= "setext_heading" and not (item and item:start() == row) then
			rows[#rows + 1] = row
			paragraphs[paragraph:id()] = paragraph
		end
	end
	for _, paragraph in pairs(paragraphs) do
		local _, col = paragraph:start()
		indent_code_below(root, paragraph:end_(), col, 2)
	end
	for _, row in ipairs(rows) do
		local col = #Items.get_line(row):match("^[%s>]*")
		vim.api.nvim_buf_set_text(0, row, col, row, col, { "- " })
	end
	return #rows > 0
end

---@return boolean # false when there's nothing to turn into an item
function M.toggle()
	local first, last = Region.selected_lines()
	first = first - 1
	while first < last and Items.is_blank(Items.get_line(first)) do
		first = first + 1
	end
	if first == last then
		return false
	end

	local root = Items.parse_with_item(first)
	if not root then
		return false
	end
	local items = Items.nodes_in_rows(root, "(list_item) @item", first, last)
	-- ones in items or block quotes don't structure the document
	local headings = vim.tbl_filter(function(heading)
		return not Items.closest(heading, { "list_item", "block_quote" })
	end, Items.nodes_in_rows(root, "[(atx_heading) (setext_heading)] @heading", first, last))
	if items[1] and items[1]:start() == first then
		local update_dependents = Config.has_checkboxes() and Checkbox.track(first + 1, last)
		local removed_box = items_to_text(items, last)
		if removed_box and update_dependents then
			update_dependents()
		end
	elseif headings[1] and headings[1]:start() == first then
		headings_to_items(root, headings, last)
	elseif not text_to_items(root, first, last) then
		return false
	end
	Region.end_visual()
	return true
end

return M
