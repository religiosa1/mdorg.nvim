--- List editing as in doom's org: new sibling items (C-RET, C-S-RET, M-RET), changing an
--- item's level (M-h, M-l) and moving it (M-j, M-k); items and lists as textobjects.
--- Actions return false when the cursor isn't in a list, so their key can fall back.
local Region = require("mdorg.region")

local M = {}

local function get_line(row)
	return vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1] or ""
end

--- Blank lines may still carry block quote markers
local function is_blank(line)
	return line:match("^[%s>]*$") ~= nil
end

---@return TSNode? innermost list item owning the cursor line
local function item_at_cursor()
	local row = vim.fn.line(".") - 1
	local line = get_line(row):gsub("%s+$", "")
	local source = 0
	if line:match("^[%s>]*[-*+]$") or line:match("^[%s>]*%d+[.)]$") then
		-- right under text an empty item isn't parsed as one: parse a copy with it filled in
		line = line .. " x"
		source = vim.api.nvim_buf_get_lines(0, 0, -1, false)
		source[row + 1] = line
		source = table.concat(source, "\n") .. "\n"
	end

	local parser
	if source == 0 then
		parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	elseif vim.treesitter.language.add("markdown") then
		parser = vim.treesitter.get_string_parser(source, "markdown")
	end
	if not parser then
		return nil
	end
	-- end of the line: its start may still belong to the parent item
	local col = math.max(#line - 1, 0)
	local node = parser:parse()[1]:root():named_descendant_for_range(row, col, row, col)
	while node and node:type() ~= "list_item" do
		node = node:parent()
	end
	return node
end

---@return integer row, integer col of the item's marker
local function marker_position(item)
	local row, col = item:start()
	-- the first item of an indented list starts before its indent
	return row, col + #get_line(row):sub(col + 1):match("^%s*")
end

---@return string? digits nil for bullets
local function item_digits(item)
	local row, col = marker_position(item)
	return get_line(row):sub(col + 1):match("^(%d+)[.)]")
end

--- Keeps the zero padding: 01 -> 02
local function add_to_digits(digits, amount)
	local width = digits:match("^0") and #digits or 1
	return ("%0" .. width .. "d"):format(tonumber(digits) + amount)
end

---@return TSNode[]
local function children_of_type(node, node_type)
	return vim.tbl_filter(function(child)
		return child:type() == node_type
	end, node:named_children())
end

--- "1. 1. 1." lists are numbered by the renderer, leave them so
local function has_same_numbers(siblings)
	return siblings[2] ~= nil and item_digits(siblings[1]) == item_digits(siblings[2])
end

--- Change the indent of rows first..last (exclusive) by editing the whitespace at `col`
local function shift_rows(first, last, col, amount)
	for row = first, last - 1 do
		local line = get_line(row)
		local spaces = line:sub(col + 1):match("^%s*")
		-- lazy continuation lines have no indent to change
		if not is_blank(line) and spaces ~= "" then
			if amount > 0 then
				vim.api.nvim_buf_set_text(0, row, col, row, col, { (" "):rep(amount) })
			elseif amount < 0 then
				vim.api.nvim_buf_set_text(0, row, col, row, col + math.min(-amount, #spaces), { "" })
			end
		end
	end
end

--- Replace the item's marker, keeping its content aligned when the width changes
local function set_marker(item, marker)
	local row, col = marker_position(item)
	local old = get_line(row):sub(col + 1):match("^%d*[-*+.)]")
	if old ~= marker then
		vim.api.nvim_buf_set_text(0, row, col, row, col + #old, { marker })
		shift_rows(row + 1, item:end_(), col, #marker - #old)
	end
end

--- The item's marker with its number changed by `amount`; bullets stay as they are
local function next_marker(item, amount)
	local row, col = marker_position(item)
	local digits, delimiter = get_line(row):sub(col + 1):match("^(%d*)([-*+.)])")
	return (digits == "" and "" or add_to_digits(digits, amount)) .. delimiter
end

--- Distance from the start of the marker to the item's content
local function content_offset(item, marker)
	local row, col = marker_position(item)
	local spacing, content = get_line(row):sub(col + 1):match("^%d*[-*+.)](%s*)(.*)$")
	-- 5+ spaces are one space and an indented code block
	local width = (content == "" or #spacing > 4) and 1 or #spacing
	return #marker + width
end

---@return TSNode[] siblings the item included
---@return integer index of the item
local function siblings_of(item)
	local siblings = children_of_type(item:parent(), "list_item")
	for index, sibling in ipairs(siblings) do
		if sibling:equal(item) then
			return siblings, index
		end
	end
	error("list item is missing from its own list")
end

--- Add empty items next to the current one and start insert mode in the outermost.
--- Like doom, never splits the text: "below" is past the item's children.
---@param direction "above"|"below"
---@param count? integer default 1
---@return boolean # false when not in a list
function M.insert_item(direction, count)
	count = count or 1
	local item = item_at_cursor()
	local list = item and item:parent()
	if not item or not list then
		return false
	end

	local below = direction == "below"
	local siblings, index = siblings_of(item)

	local start_row, start_col = marker_position(item)
	local digits = item_digits(item)
	local line = get_line(start_row)
	local delimiter, spacing, content = line:sub(start_col + 1):match("^%d*([-*+.)])(%s*)(.*)$")
	local checkbox = (content .. " "):match("^%[[ xX-]%]%s") and "[ ] " or ""

	-- loose lists stay loose: repeat the blank line separating the neighbours
	local separator
	local later_sibling = siblings[index + 1] or (index > 1 and item)
	if later_sibling then
		local before = get_line(later_sibling:start() - 1)
		separator = is_blank(before) and before or nil
	end

	local renumber = digits and not has_same_numbers(siblings)
	if renumber then
		for i = #siblings, below and index + 1 or index, -1 do
			set_marker(siblings[i], next_marker(siblings[i], count))
		end
	end

	-- ponytail: "above" in "- - a" lands before the outer item, handle if such lists ever come up
	local indent = line:sub(1, start_col):gsub("[^>%s]", " ")
	local suffix = delimiter .. (spacing == "" and " " or spacing) .. checkbox
	-- all at once: an empty item right under text isn't parsed as an item, so it can't be a base for the next one
	local lines = {}
	for i = 1, count do
		local number = renumber and add_to_digits(digits, below and i or i - 1) or digits or ""
		local new_line = indent .. number .. suffix
		if below and separator then
			table.insert(lines, separator)
		end
		table.insert(lines, new_line)
		if not below and separator then
			table.insert(lines, separator)
		end
	end

	local row = start_row
	if below then
		row = item:end_()
		while row - 1 > start_row and is_blank(get_line(row - 1)) do
			row = row - 1
		end
	end
	vim.api.nvim_buf_set_lines(0, row, row, false, lines)
	local new_row = below and row + #lines or row + 1
	vim.api.nvim_win_set_cursor(0, { new_row, #get_line(new_row - 1) })
	vim.cmd.startinsert({ bang = true })
	return true
end

--- As org's M-RET: above when the cursor is at or before the item's text, else below
---@param count? integer default 1
---@return boolean # false when not in a list
function M.insert_item_at_cursor(count)
	local item = item_at_cursor()
	if not item then
		return false
	end
	local row, col = marker_position(item)
	local cursor = vim.api.nvim_win_get_cursor(0)
	local marker, content = get_line(row):sub(col + 1):match("^(%d*[-*+.)]%s*)(.*)$")
	local checkbox = content:match("^%[[ xX-]%]%s+") or ""
	local before_text = content ~= "" and cursor[1] == row + 1 and cursor[2] <= col + #marker + #checkbox
	return M.insert_item(before_text and "above" or "below", count)
end

--- Move the item into the previous sibling; its own children become its siblings
---@return string? problem
local function indent(item)
	local siblings, index = siblings_of(item)
	local new_parent = siblings[index - 1]
	if not new_parent then
		return "Cannot indent the first item of a list"
	end
	local row, col = marker_position(item)
	local kid_list = children_of_type(item, "list")[1]
	local kids = kid_list and children_of_type(kid_list, "list_item") or {}
	local kids_row, kids_col = item:end_(), 0
	if kids[1] then
		kids_row, kids_col = marker_position(kids[1])
		if kids_row == row then
			return "Cannot indent an item starting with a list"
		end
	end

	local _, parent_col = marker_position(new_parent)
	local new_col = parent_col + content_offset(new_parent, next_marker(new_parent, 0))
	local marker = next_marker(item, 0):gsub("^%d+", "1")
	local step = 1
	local last_block = new_parent:named_child(new_parent:named_child_count() - 1)
	if last_block and last_block:type() == "list" then
		local new_siblings = children_of_type(last_block, "list_item")
		local last = new_siblings[#new_siblings]
		step = has_same_numbers(new_siblings) and 0 or 1
		_, new_col = marker_position(last)
		marker = next_marker(last, step)
	end

	if not has_same_numbers(siblings) then
		for i = index + 1, #siblings do
			set_marker(siblings[i], next_marker(siblings[i], -1))
		end
	end
	for i, kid in ipairs(kids) do
		set_marker(kid, (marker:gsub("^%d+", function(digits)
			return add_to_digits(digits, i * step)
		end)))
	end
	shift_rows(kids_row, item:end_(), col, new_col - kids_col)

	local old_marker = next_marker(item, 0)
	vim.api.nvim_buf_set_text(0, row, col, row, col + #old_marker, { (" "):rep(new_col - col) .. marker })
	shift_rows(row + 1, kids_row, col, new_col - col + #marker - #old_marker)
end

--- Move the item after its parent; the siblings below it become its children
---@return string? problem
local function outdent(item)
	local parent = item:parent():parent()
	if not parent or parent:type() ~= "list_item" then
		return "Cannot outdent a top level item"
	end
	if children_of_type(item, "list")[1] then
		return "Cannot outdent an item without its children"
	end
	local row, col = marker_position(item)
	local parent_row, new_col = marker_position(parent)
	if parent_row == row then
		return "Cannot outdent an item on its parent's line"
	end

	local siblings, index = siblings_of(item)
	local uncles, parent_index = siblings_of(parent)
	local step = has_same_numbers(uncles) and 0 or 1
	local marker = next_marker(parent, step)
	for i = parent_index + 1, #uncles do
		set_marker(uncles[i], next_marker(uncles[i], step))
	end
	if not has_same_numbers(siblings) then
		for i = index + 1, #siblings do
			set_marker(siblings[i], (next_marker(siblings[i], 0):gsub("^%d+", tostring(i - index))))
		end
	end
	-- the rest of the parent now follows the item, so has to line up with its content
	shift_rows(item:end_(), parent:end_(), new_col, new_col + content_offset(item, marker) - col)

	local old_marker = next_marker(item, 0)
	vim.api.nvim_buf_set_text(0, row, new_col, row, col + #old_marker, { marker })
	shift_rows(row + 1, item:end_(), new_col, new_col - col + #marker - #old_marker)
end

--- Change the level of the current item only, as org's M-left/right (M-h/M-l in doom)
---@param direction "indent"|"outdent"
---@return boolean # false when not in a list
function M.change_level(direction)
	local item = item_at_cursor()
	if not item then
		return false
	end
	local cursor = vim.api.nvim_win_get_cursor(0)
	local from_end = #vim.api.nvim_get_current_line() - cursor[2]
	local problem = (direction == "indent" and indent or outdent)(item)
	if problem then
		vim.notify(problem, vim.log.levels.WARN, { title = "mdorg" })
		return true
	end
	-- keep the cursor on the same text
	local col = math.max(#vim.api.nvim_get_current_line() - from_end, 0)
	vim.api.nvim_win_set_cursor(0, { cursor[1], col })
	return true
end

---Whether the item's line starts with the marker of another item (`- - a`)
---@param item TSNode
---@return boolean
local function shares_line(item)
	local row, col = marker_position(item)
	return get_line(row):sub(1, col):match("[^%s>]") ~= nil
end

---@param item TSNode
---@return integer first 0-based row
---@return integer last 0-based row past the item, without its trailing blank lines
local function item_rows(item)
	local first, last = item:start(), item:end_()
	while last - 1 > first and is_blank(get_line(last - 1)) do
		last = last - 1
	end
	return first, last
end

---Swap the item with its neighbour. Numbers and the blank lines between stay in place.
---@param item TSNode
---@param direction "up"|"down"
---@return string? problem
---@return integer? row new 0-based row of the item
local function move(item, direction)
	local siblings, index = siblings_of(item)
	local neighbour = siblings[direction == "up" and index - 1 or index + 1]
	if not neighbour then
		return ("Cannot move this item further %s"):format(direction)
	end
	local upper, lower = item, neighbour
	if direction == "up" then
		upper, lower = neighbour, item
	end
	if shares_line(upper) then
		return "Cannot move an item on its parent's line"
	end

	local upper_marker, lower_marker = next_marker(upper, 0), next_marker(lower, 0)
	set_marker(upper, lower_marker)
	set_marker(lower, upper_marker)

	local upper_first, upper_last = item_rows(upper)
	local lower_first, lower_last = item_rows(lower)
	local lines = vim.api.nvim_buf_get_lines(0, lower_first, lower_last, false)
	vim.list_extend(lines, vim.api.nvim_buf_get_lines(0, upper_last, lower_first, false))
	vim.list_extend(lines, vim.api.nvim_buf_get_lines(0, upper_first, upper_last, false))
	vim.api.nvim_buf_set_lines(0, upper_first, lower_last, false, lines)
	return nil, direction == "up" and upper_first or lower_last - (upper_last - upper_first)
end

---Move the current item with its children past the next or previous one (org-move-item-down)
---@param direction "up"|"down"
---@param count? integer default 1; stops at the end of the list
---@return boolean # false when not in a list
function M.move_item(direction, count)
	for _ = 1, count or 1 do
		local item = item_at_cursor()
		if not item then
			return false
		end
		local cursor = vim.api.nvim_win_get_cursor(0)
		local from_end = #vim.api.nvim_get_current_line() - cursor[2]
		local offset = cursor[1] - 1 - item:start()
		local problem, row = move(item, direction)
		if problem or not row then
			vim.notify(problem or "", vim.log.levels.WARN, { title = "mdorg" })
			return true
		end
		-- keep the cursor on the same text; it may have been on a blank line after the item
		local lnum = math.min(row + offset + 1, vim.api.nvim_buf_line_count(0))
		vim.api.nvim_win_set_cursor(0, { lnum, math.max(#get_line(lnum - 1) - from_end, 0) })
	end
	return true
end

---Text of an item: without its marker and checkbox, children included
---@param item TSNode
---@return mdorg.Region
local function item_text(item)
	local _, last = item_rows(item)
	local row, col = marker_position(item)
	local marker, content = get_line(row):sub(col + 1):match("^(%d*[-*+.)]%s*)(.*)$")
	local checkbox = (content .. " "):match("^%[[ xX-]%]%s+") or ""
	local start = math.min(col + #marker + #checkbox, #get_line(row))
	local is_empty = last == row + 1 and start == #get_line(row)
	return {
		from = { line = row + 1, col = start + 1 },
		to = not is_empty and { line = last, col = math.max(1, #get_line(last - 1)) } or nil,
		vis_mode = "v",
	}
end

---The item under the cursor, the ones it's nested in and the whole list, innermost first.
---"a" is lines, with the blank lines up to the next item or below the list; "i" an item's
---text without its marker and checkbox, or the list's lines.
---@param _ "item" the only kind there is
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
function M.regions(_, ai_type)
	local regions = {}
	local node, list = item_at_cursor(), nil
	while node do
		if node:type() == "list" then
			list = node
		elseif node:type() == "list_item" and ai_type == "i" then
			regions[#regions + 1] = item_text(node)
		elseif node:type() == "list_item" and not shares_line(node) then
			local first, last = item_rows(node)
			local siblings, index = siblings_of(node)
			regions[#regions + 1] =
				Region.linewise(first + 1, siblings[index + 1] and siblings[index + 1]:start() or last)
		end
		node = node:parent()
	end
	if list then
		local first, last = item_rows(list)
		regions[#regions + 1] = Region.linewise(first + 1, ai_type == "a" and Region.with_blank_below(last) or last)
	end
	return regions
end

---Visually select an item or list, for `x` and `o` mappings. A count, or repeating it in
---visual mode, selects the enclosing ones.
---@param kind "item"
---@param ai_type mdorg.TextobjectType
---@return boolean # false when not in a list
function M.select_textobject(kind, ai_type)
	return Region.select(M.regions(kind, ai_type))
end

---Same textobject as a mini.ai spec
---@param kind "item"
function M.mini_ai_spec(kind)
	return Region.mini_ai_spec(function(ai_type)
		return M.regions(kind, ai_type)
	end)
end

return M
