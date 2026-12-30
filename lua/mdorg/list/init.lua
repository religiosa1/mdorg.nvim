--- List editing as in doom's org: new sibling items (C-RET, C-S-RET, M-RET), changing an
--- item's level (M-h, M-l) and moving it (M-j, M-k), checkboxes; items and lists as textobjects.
--- Actions return false when the cursor isn't in a list, so their key can fall back.
local Checkbox = require("mdorg.list.checkbox")
local Config = require("mdorg.list.config")
local Cookies = require("mdorg.list.cookies")
local Items = require("mdorg.list.items")
local Region = require("mdorg.region")

local M = {}

M.setup = Config.setup
---@param action function
---@return function # returns false with checkboxes turned off
local function unless_off(action)
	return function(...)
		return Config.has_checkboxes() and action(...)
	end
end

M.toggle_checkbox = unless_off(Checkbox.toggle)
M.toggle_checkbox_presence = unless_off(Checkbox.toggle_presence)
M.update_statcookies = unless_off(Cookies.update)
local refresh_checkboxes = unless_off(Checkbox.refresh)

--- Keeps the zero padding: 01 -> 02
local function add_to_digits(digits, amount)
	local width = digits:match("^0") and #digits or 1
	return ("%0" .. width .. "d"):format(tonumber(digits) + amount)
end

--- "1. 1. 1." lists are numbered by the renderer, leave them so
local function has_same_numbers(siblings)
	return siblings[2] ~= nil and Items.parse_item(siblings[1]).digits == Items.parse_item(siblings[2]).digits
end

--- Replace the item's marker, keeping its content aligned when the width changes
local function set_marker(item, marker)
	local row, col = Items.marker_position(item)
	local old = Items.parse_item(item).marker
	if old ~= marker then
		vim.api.nvim_buf_set_text(0, row, col, row, col + #old, { marker })
		Items.shift_rows(row + 1, item:end_(), col, #marker - #old)
	end
end

--- The item's marker with its number changed by `amount`; bullets stay as they are
local function next_marker(item, amount)
	local line = Items.parse_item(item)
	return (line.digits and add_to_digits(line.digits, amount) or "") .. line.delimiter
end

--- Distance from the start of the marker to the item's content
local function content_offset(item, marker)
	local line = Items.parse_item(item)
	-- 5+ spaces are one space and an indented code block
	local width = (line.content == "" or #line.spacing > 4) and 1 or #line.spacing
	return #marker + width
end

---@param siblings TSNode[]
---@return string? # blank line between the items; nil unless all of them are separated by one:
---a single gap may split a list into groups
local function separator_of(siblings)
	local separator
	for i = 2, #siblings do
		separator = Items.get_line(siblings[i]:start() - 1)
		if not Items.is_blank(separator) then
			return nil
		end
	end
	return separator
end

--- Add empty items next to the current one and start insert mode in the outermost.
--- Like doom, never splits the text: "below" is past the item's children.
---@param direction "above"|"below"
---@param count? integer default 1
---@return boolean # false when not in a list
function M.insert_item(direction, count)
	count = count or 1
	local item = Items.item_at_cursor()
	local list = item and item:parent()
	if not item or not list then
		return false
	end

	local below = direction == "below"
	local siblings, index = Items.siblings_of(item)

	local start_row, start_col = Items.marker_position(item)
	local line = Items.parse_item(item)
	local digits = line.digits
	local checkbox = line.state and Config.box("unchecked") .. " " or ""

	local separator = separator_of(siblings)
	local renumber = digits and not has_same_numbers(siblings)
	if renumber then
		for i = #siblings, below and index + 1 or index, -1 do
			set_marker(siblings[i], next_marker(siblings[i], count))
		end
	end

	-- TODO: "above" in "- - a" lands before the outer item, handle if such lists ever come up
	local indent = Items.get_line(start_row):sub(1, start_col):gsub("[^>%s]", " ")
	local suffix = line.delimiter .. (line.spacing == "" and " " or line.spacing) .. checkbox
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
		_, row = Items.item_rows(item)
	end
	vim.api.nvim_buf_set_lines(0, row, row, false, lines)
	local new_row = below and row + #lines or row + 1
	vim.api.nvim_win_set_cursor(0, { new_row, #Items.get_line(new_row - 1) })
	if line.state then
		refresh_checkboxes()
	end
	vim.cmd.startinsert({ bang = true })
	return true
end

--- As org's M-RET: above when the cursor is at or before the item's text, else below
---@param count? integer default 1
---@return boolean # false when not in a list
function M.insert_item_at_cursor(count)
	local item = Items.item_at_cursor()
	if not item then
		return false
	end
	local row, content_col = Items.content_position(item)
	local cursor = vim.api.nvim_win_get_cursor(0)
	local line = Items.parse_item(item)
	local text_col = content_col + #line.box
	local before_text = line.content ~= "" and cursor[1] == row + 1 and cursor[2] <= text_col
	return M.insert_item(before_text and "above" or "below", count)
end

--- Move the item into the previous sibling; its own children become its siblings
---@return string? problem
local function indent(item)
	local siblings, index = Items.siblings_of(item)
	local new_parent = siblings[index - 1]
	if not new_parent then
		return "Cannot indent the first item of a list"
	end
	local row, col = Items.marker_position(item)
	local kid_list = Items.children_of_type(item, "list")[1]
	local kids = kid_list and Items.children_of_type(kid_list, "list_item") or {}
	local kids_row, kids_column = item:end_(), 0
	if kids[1] then
		kids_row, kids_column = kids[1]:start(), Items.marker_column(kids[1])
		if kids_row == row then
			return "Cannot indent an item starting with a list"
		end
	end

	local column = Items.marker_column(item)
	local new_column = Items.marker_column(new_parent) + content_offset(new_parent, Items.parse_item(new_parent).marker)
	local marker = Items.parse_item(item).marker:gsub("^%d+", "1")
	local step = 1
	local last_block = new_parent:named_child(new_parent:named_child_count() - 1)
	if last_block and last_block:type() == "list" then
		local new_siblings = Items.children_of_type(last_block, "list_item")
		local last = new_siblings[#new_siblings]
		step = has_same_numbers(new_siblings) and 0 or 1
		new_column = Items.marker_column(last)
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
	Items.shift_rows(kids_row, item:end_(), col, new_column - kids_column)

	local old_marker = Items.parse_item(item).marker
	vim.api.nvim_buf_set_text(0, row, col, row, col + #old_marker, { (" "):rep(new_column - column) .. marker })
	Items.shift_rows(row + 1, kids_row, col, new_column - column + #marker - #old_marker)
end

--- Move the item after its parent; the siblings below it become its children
---@return string? problem
local function outdent(item)
	local parent = item:parent():parent()
	if not parent or parent:type() ~= "list_item" then
		return "Cannot outdent a top level item"
	end
	if Items.children_of_type(item, "list")[1] then
		return "Cannot outdent an item without its children"
	end
	local row, col = Items.marker_position(item)
	local parent_row, new_col = Items.marker_position(parent)
	if parent_row == row then
		return "Cannot outdent an item on its parent's line"
	end

	local column_change = Items.marker_column(parent) - Items.marker_column(item)
	local siblings, index = Items.siblings_of(item)
	local uncles, parent_index = Items.siblings_of(parent)
	local step = has_same_numbers(uncles) and 0 or 1
	local marker = next_marker(parent, step)
	for i = parent_index + 1, #uncles do
		set_marker(uncles[i], next_marker(uncles[i], step))
	end
	if not has_same_numbers(siblings) then
		for i = index + 1, #siblings do
			set_marker(siblings[i], (Items.parse_item(siblings[i]).marker:gsub("^%d+", tostring(i - index))))
		end
	end
	-- the rest of the parent now follows the item, so has to line up with its content
	Items.shift_rows(item:end_(), parent:end_(), new_col, column_change + content_offset(item, marker))

	local old_marker = Items.parse_item(item).marker
	vim.api.nvim_buf_set_text(0, row, new_col, row, col + #old_marker, { marker })
	Items.shift_rows(row + 1, item:end_(), new_col, column_change + #marker - #old_marker)
end

--- Change the level of the current item only, as org's M-left/right (M-h/M-l in doom)
---@param direction "indent"|"outdent"
---@return boolean # false when not in a list
function M.change_level(direction)
	local item = Items.item_at_cursor()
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
	refresh_checkboxes()
	return true
end

---Swap the item with its neighbour. Numbers and the blank lines between stay in place.
---@param item TSNode
---@param direction "up"|"down"
---@return string? problem
---@return integer? row new 0-based row of the item
local function move(item, direction)
	local siblings, index = Items.siblings_of(item)
	local neighbour = siblings[direction == "up" and index - 1 or index + 1]
	if not neighbour then
		return ("Cannot move this item further %s"):format(direction)
	end
	local upper, lower = item, neighbour
	if direction == "up" then
		upper, lower = neighbour, item
	end
	if Items.shares_line(upper) then
		return "Cannot move an item on its parent's line"
	end

	local upper_marker, lower_marker = Items.parse_item(upper).marker, Items.parse_item(lower).marker
	set_marker(upper, lower_marker)
	set_marker(lower, upper_marker)

	local upper_first, upper_last = Items.item_rows(upper)
	local lower_first, lower_last = Items.item_rows(lower)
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
		local item = Items.item_at_cursor()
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
		vim.api.nvim_win_set_cursor(0, { lnum, math.max(#Items.get_line(lnum - 1) - from_end, 0) })
	end
	return true
end

-- org's order; numbers are kept between "." and ")"
local NEXT_DELIMITER = { ["-"] = "+", ["+"] = "*", ["*"] = ".", ["."] = ")", [")"] = "-" }

---Change the bullets of the current item's list to the next kind: - + * 1. 1)
---(org-cycle-list-bullet)
---@return boolean # false when not in a list
function M.cycle_bullet()
	local item = Items.item_at_cursor()
	if not item then
		return false
	end
	local siblings = Items.siblings_of(item)
	local delimiter = NEXT_DELIMITER[Items.parse_item(siblings[1]).delimiter]
	local is_ordered = delimiter == "." or delimiter == ")"
	for i = #siblings, 1, -1 do
		local digits = is_ordered and (Items.parse_item(siblings[i]).digits or tostring(i)) or ""
		set_marker(siblings[i], digits .. delimiter)
	end
	return true
end

---Turn a line of text or a heading into a list item, or an item into text (org-toggle-item).
---In visual mode do to all lines what the first one needs.
---@return boolean # false when the line can't be an item
function M.toggle_item()
	return require("mdorg.list.toggle").toggle()
end

---Text of an item without its checkbox, whichever characters are configured
---@param text string
---@return string
function M.strip_checkbox(text)
	return text:sub(#Items.parse_box(text) + 1)
end

---For taking items out of a list by other means: call it before the edit, and what it returns
---after, to update the checkboxes of their parents and the cookies around
---@param first integer 1-based line
---@param last integer
---@return fun()
function M.track_items(first, last)
	return Config.has_checkboxes() and Checkbox.track(first, last) or function() end
end

---Text of an item: without its marker and checkbox, children included
---@param item TSNode
---@return mdorg.Region
local function item_text(item)
	local _, last = Items.item_rows(item)
	local row, content_col = Items.content_position(item)
	local text_col = content_col + #Items.parse_item(item).box
	return Region.charwise(row + 1, text_col + 1, last, #Items.get_line(last - 1))
end

---The item under the cursor, the ones it's nested in and the whole list, innermost first.
---"a" is lines, with the blank lines up to the next item or below the list; "i" an item's
---text without its marker and checkbox, or the list's lines.
---@param _ "item" the only kind there is
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
function M.regions(_, ai_type)
	local regions = {}
	local node, list = Items.item_at_cursor(), nil
	while node do
		if node:type() == "list" then
			list = node
		elseif node:type() == "list_item" and ai_type == "i" then
			regions[#regions + 1] = item_text(node)
		elseif node:type() == "list_item" and not Items.shares_line(node) then
			local first, last = Items.item_rows(node)
			local siblings, index = Items.siblings_of(node)
			regions[#regions + 1] =
				Region.linewise(first + 1, siblings[index + 1] and siblings[index + 1]:start() or last)
		end
		node = node:parent()
	end
	if list then
		local first, last = Items.item_rows(list)
		regions[#regions + 1] = Region.linewise(first + 1, ai_type == "a" and Region.with_blank_below(last) or last)
	end
	return regions
end

M.select_textobject, M.mini_ai_spec = Region.textobject_functions(M.regions)

return M
