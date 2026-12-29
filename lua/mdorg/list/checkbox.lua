-- Checkboxes of list items, as in org: the one of a parent follows its children.
local Config = require("mdorg.list.config")
local Cookies = require("mdorg.list.cookies")
local Items = require("mdorg.list.items")
local Region = require("mdorg.region")

local M = {}

---@param item TSNode
---@return mdorg.CheckboxState?
local function state_of(item)
	return Items.parse_item(item).state
end

-- TODO: each checkbox is a separate edit, slow from about 1000 of them at once; if lists get
-- that long, collect the lines and write them together
---@param item TSNode with a checkbox
---@param state mdorg.CheckboxState
local function set_state(item, state)
	local line = Items.parse_item(item)
	if line.state ~= state then
		local row, col = Items.content_position(item)
		vim.api.nvim_buf_set_text(0, row, col, row, col + #vim.trim(line.box), { Config.box(state) })
	end
end

---@param state mdorg.CheckboxState
---@return mdorg.CheckboxState
local function opposite(state)
	return state == "checked" and "unchecked" or "checked"
end

---@param items TSNode[]
---@return mdorg.CheckboxState? nil when none has a checkbox
local function combined_state(items)
	local combined
	for _, item in ipairs(items) do
		local state = state_of(item)
		if state and combined and state ~= combined then
			return "partial"
		end
		combined = state or combined
	end
	return combined
end

---Set the checkbox of an item after its children, if they have any
---@param item TSNode
local function follow_children(item)
	local state = state_of(item) and combined_state(Items.children_of(item))
	if state then
		set_state(item, state)
	end
end

---Set the checkboxes of parents in a list after their children
---@param list TSNode
local function fix_parents(list)
	for _, item in ipairs(Items.children_of_type(list, "list_item")) do
		for _, nested in ipairs(Items.children_of_type(item, "list")) do
			fix_parents(nested)
		end
		follow_children(item)
	end
end

---@param item TSNode
---@return TSNode? item it's nested in; a block quote in between separates them
local function parent_item(item)
	local container = Items.closest(item:parent():parent(), { "list_item", "block_quote" })
	return container and container:type() == "list_item" and container or nil
end

---@param item TSNode
---@return TSNode list the item is in, at any depth
local function outermost_list(item)
	local parent = parent_item(item)
	return parent and outermost_list(parent) or assert(item:parent())
end

---@param items TSNode[]
local function fix_lists(items)
	local fixed = {}
	for _, item in ipairs(items) do
		local list = outermost_list(item)
		if not fixed[list:id()] then
			fixed[list:id()] = true
			fix_parents(list)
		end
	end
end

---Fix only what the items are nested in: other parents may be set by hand
---@param items TSNode[]
local function fix_ancestors(items)
	local ancestors, seen = {}, {}
	for _, item in ipairs(items) do
		local parent = parent_item(item)
		while parent and state_of(parent) and not seen[parent:id()] do
			seen[parent:id()] = true
			ancestors[#ancestors + 1] = parent
			parent = parent_item(parent)
		end
	end
	-- the innermost first: outer ones depend on them
	table.sort(ancestors, function(a, b)
		return select(3, a:start()) > select(3, b:start())
	end)
	vim.iter(ancestors):each(follow_children)
end

---@param items TSNode[] that changed
local function update_parents(items)
	if Config.options.on_parent_toggle == "ignore" then
		fix_ancestors(items)
	else
		fix_lists(items)
	end
end

---Bring the parents of the list under the cursor and the cookies around it up to date
function M.refresh()
	local item = Items.item_at_cursor()
	if item then
		update_parents({ item })
		Cookies.update()
	end
end

---Rows the actions work on instead of the current item: the selection, or below the heading
---the cursor is on
---@param root TSNode
---@return integer? first 0-based, nil without a selection or a heading
---@return integer? last 0-based, exclusive
local function range_at_cursor(root)
	local cursor_row = vim.fn.line(".") - 1
	if Region.visual_mode() then
		local anchor_row = vim.fn.line("v") - 1
		return math.min(anchor_row, cursor_row), math.max(anchor_row, cursor_row) + 1
	end
	local first, last, on_heading = Items.section_rows(root, cursor_row)
	if on_heading then
		return first, last
	end
end

---@return TSNode[]? items nil without a selection or a heading
local function items_in_range()
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return nil
	end
	local root = parser:parse()[1]:root()
	local first, last = range_at_cursor(root)
	if not first then
		return nil
	end
	local items = {}
	local query = vim.treesitter.query.parse("markdown", "(list_item) @item")
	for _, item in query:iter_captures(root, 0, first, last) do
		local row = item:start()
		if row >= first and row < last then
			items[#items + 1] = item
		end
	end
	return items
end

---Update what depends on the items, and end the selection as an operator would
---@param items TSNode[]
local function finish(items)
	update_parents(items)
	Cookies.update_around(items)
	if Region.visual_mode() then
		vim.cmd("normal! \27")
	end
end

---@param item TSNode
---@param state mdorg.CheckboxState
local function set_children(item, state)
	for _, child in ipairs(Items.children_of(item)) do
		if state_of(child) then
			set_state(child, state)
		end
		set_children(child, state)
	end
end

---@param items TSNode[]
---@return boolean # false when none has a checkbox
local function toggle_all(items)
	local with_box = vim.tbl_filter(state_of, items)
	if #with_box == 0 then
		return false
	end
	local on_parent_toggle = Config.options.on_parent_toggle
	local before = vim.tbl_map(state_of, with_box)
	local state = opposite(before[1])
	local changed = vim.tbl_filter(function(item)
		return state_of(item) ~= state
	end, with_box)
	for _, item in ipairs(with_box) do
		set_state(item, state)
		if on_parent_toggle == "toggle" then
			set_children(item, state)
		end
	end
	-- a selected child that stays as it was doesn't undo setting its parent
	finish(on_parent_toggle == "ignore" and changed or with_box)
	if vim.deep_equal(before, vim.tbl_map(state_of, with_box)) then
		vim.notify("This checkbox follows the ones below it", vim.log.levels.INFO, { title = "mdorg" })
	end
	return true
end

---Whether the cursor is on the item's text, not in a code block or on a blank line in it
---@param item TSNode
---@return boolean
local function is_on_text(item)
	local row = vim.fn.line(".") - 1
	if row == item:start() then
		return true
	end
	return not Items.is_blank(Items.get_line(row))
		and vim.iter(Items.children_of_type(item, "paragraph")):any(function(paragraph)
			local first, _, last, last_col = paragraph:range()
			return row >= first and (row < last or (row == last and last_col > 0))
		end)
end

---Toggle the checkbox of the current item (org-toggle-checkbox). In visual mode or on a
---heading, set all in the selection or the section to the opposite of the first one.
---@param opts? { text_only?: boolean } text_only: only when the cursor is on the text of an item
---@return boolean # false when there's no checkbox
function M.toggle(opts)
	local text_only = opts and opts.text_only
	local items = not text_only and items_in_range()
	if items then
		return toggle_all(items)
	end
	local item = Items.item_at_cursor()
	if not item or (text_only and not is_on_text(item)) then
		return false
	end
	return toggle_all({ item })
end

---Whether the item starts with text: a checkbox would break a code block or a nested list
---@param item TSNode
---@return boolean
local function can_have_box(item)
	for child in item:iter_children() do
		local type = child:type()
		if child:named() and not type:match("^list_marker") and not type:match("^task_list_marker") then
			return type == "paragraph"
		end
	end
	return true
end

---Add a checkbox to the current item, or remove it (org's C-u org-toggle-checkbox). In visual
---mode or on a heading, do to all items what the first one needs.
---@return boolean # false when there's no item that can have one
function M.toggle_presence()
	local items = items_in_range() or { Items.item_at_cursor() }
	items = vim.tbl_filter(can_have_box, items)
	if #items == 0 then
		return false
	end
	local remove = state_of(items[1]) ~= nil
	for _, item in ipairs(items) do
		local row, col = Items.content_position(item)
		local line = Items.parse_item(item)
		if remove then
			vim.api.nvim_buf_set_text(0, row, col, row, col + #line.box, { "" })
		elseif not line.state then
			local space = line.spacing == "" and " " or ""
			vim.api.nvim_buf_set_text(0, row, col, row, col, { space .. Config.box("unchecked") .. " " })
		end
	end
	finish(items)
	return true
end

return M
