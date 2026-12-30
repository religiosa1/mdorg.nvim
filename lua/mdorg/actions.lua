-- What an org key does depends on what's under the cursor. Each action here is a chain of
-- element handlers: the first one that doesn't return false has handled it. When all of them
-- pass, the action returns false too, so that its key can do what it usually does.
local Config = require("mdorg.config")
local Region = require("mdorg.region")

local M = {}

---@alias mdorg.Handler { [1]: mdorg.Module, [2]: fun(module: table): boolean? } gets the module it names

-- insert mode has no count of its own, v:count1 may be stale there
local function get_count()
	return vim.fn.mode() == "i" and 1 or vim.v.count1
end

---Table edit that realigns it: passes while the user has that turned off
---@param edit fun(tables: table): boolean?
---@return mdorg.Handler
local function table_edit(edit)
	return {
		"table",
		function(tables)
			return tables.realign_allowed() and edit(tables)
		end,
	}
end

---Table navigation: with realigning turned off it only moves the cursor
---@param method "next_cell" | "prev_cell" | "next_row"
---@return mdorg.Handler
local function table_nav(method)
	return {
		"table",
		function(tables)
			return tables[method]({ align = tables.realign_allowed() })
		end,
	}
end

---Whether <CR> would insert the match selected in the completion menu: not after e.g.
---<C-n>, which has inserted it already
---@return boolean
local function has_pending_completion()
	if vim.fn.pumvisible() == 0 then
		return false
	end
	local word = vim.tbl_get(vim.fn.complete_info({ "completed" }), "completed", "word")
	local before_cursor = vim.api.nvim_get_current_line():sub(1, vim.api.nvim_win_get_cursor(0)[2])
	return word ~= nil and not vim.endswith(before_cursor, word)
end

---@param tables table
---@param direction Direction
local function move_row_or_column(tables, direction)
	if direction == "up" or direction == "down" then
		tables.move_row(direction)
	else
		tables.move_column(direction)
	end
end

---Move a table row or column; at the edge of the table there's nothing to fall back to
---@param direction Direction
---@return mdorg.Handler
local function table_move(direction)
	return table_edit(function(tables)
		if not tables.in_table() then
			return false
		end
		for _ = 1, get_count() do
			move_row_or_column(tables, direction)
		end
	end)
end

---Call a method with fixed arguments
---@param module mdorg.Module
---@param method string
---@return mdorg.Handler
local function call(module, method, ...)
	local args = { ... }
	return {
		module,
		function(loaded)
			return loaded[method](unpack(args))
		end,
	}
end

---@param method "move_up" | "move_down"
---@return mdorg.Handler
local function heading_move(method)
	return {
		"subtree",
		function(subtree)
			return subtree.is_heading() and subtree[method](get_count())
		end,
	}
end

---@param direction "up" | "down"
---@return mdorg.Handler
local function list_move(direction)
	return {
		"list",
		function(list)
			return list.move_item(direction, get_count())
		end,
	}
end

---@param position "before" | "after"
---@return mdorg.Handler
local function insert_row(position)
	return {
		"table",
		function(tables)
			return tables.insert_row({ position = position, insert = true, count = get_count() })
		end,
	}
end

---@param direction "above" | "below"
---@return mdorg.Handler
local function insert_item(direction)
	return {
		"list",
		function(list)
			return list.insert_item(direction, get_count())
		end,
	}
end

---@param label string
---@param action fun(tables: table, direction: Direction, session: table) `session` is a table kept until the mode ends
---@return mdorg.Handler
local function table_mode(label, action)
	return {
		"table",
		function(tables)
			if not tables.in_table() then
				return false
			end
			local session = {}
			require("mdorg.hydra").start(label, function(direction)
				action(tables, direction, session)
			end)
		end,
	}
end

---Toggle headings, with the list module's checkboxes and counters
---@param subtree table
---@return boolean
local function toggle_heading(subtree)
	if not Config.uses("list") then
		return subtree.toggle_heading()
	end
	local list = require("mdorg.list")
	local update_dependents = list.track_items(Region.selected_lines())
	local removed_box = false
	local handled = subtree.toggle_heading({
		strip_checkbox = function(text)
			local stripped = list.strip_checkbox(text)
			removed_box = removed_box or stripped ~= text
			return stripped
		end,
	})
	if removed_box then
		update_dependents()
	end
	return handled
end

local next_row = table_nav("next_row")

---@type table<string, mdorg.Handler[]>
M.chains = {
	-- doom's RET: follow the link or footnote, type a new value into the cell, update the cookie, toggle the checkbox
	dwim = {
		call("link", "follow"),
		call("link", "follow_footnote"),
		table_edit(function(tables)
			return tables.blank_cell({ insert = true })
		end),
		call("list", "update_statcookies", { at_cursor = true }),
		call("list", "toggle_checkbox", { text_only = true }),
	},
	next_row = {
		{
			"table",
			function(tables)
				return not has_pending_completion() and next_row[2](tables)
			end,
		},
	},
	next_cell = { table_nav("next_cell") },
	prev_cell = { table_nav("prev_cell") },
	-- vim's o/O, where they'd break a table
	open_below = {
		table_edit(function(tables)
			return tables.insert_row({ insert = true })
		end),
	},
	open_above = {
		table_edit(function(tables)
			local cell = tables.cursor_cell()
			-- there are no rows above the header: that's a line outside the table
			if cell and cell.row == 1 then
				return false
			end
			return tables.insert_row({ position = "before", insert = true })
		end),
	},
	-- doom's C-RET / C-S-RET
	insert_below = { insert_row("after"), insert_item("below") },
	insert_above = { insert_row("before"), insert_item("above") },
	-- org-meta-return, respecting content as in doom
	meta_return = {
		{
			"list",
			function(list)
				return list.insert_item_at_cursor(get_count())
			end,
		},
		call("subtree", "insert_heading"),
	},
	-- org's M-arrows
	move_left = { table_move("left"), call("subtree", "promote_heading"), call("list", "change_level", "outdent") },
	move_right = { table_move("right"), call("subtree", "demote_heading"), call("list", "change_level", "indent") },
	move_up = { table_move("up"), heading_move("move_up"), list_move("up") },
	move_down = { table_move("down"), heading_move("move_down"), list_move("down") },
	-- org-ctrl-c-minus
	cycle_bullet = {
		call("list", "cycle_bullet"),
		call("list", "toggle_item"),
	},
	-- org-ctrl-c-star
	toggle_heading = { { "subtree", toggle_heading } },
	promote_heading = { call("subtree", "promote_heading") },
	demote_heading = { call("subtree", "demote_heading") },
	-- hjkl modes, see mdorg.hydra
	table_move_mode = { table_mode("Move row/column", move_row_or_column) },
	cell_move_mode = {
		-- carry the cell: the table ends up with just origin and target swapped
		table_mode("Move cell", function(tables, direction, carry)
			tables.move_cell(direction, carry)
		end),
	},
	table_insert_mode = {
		table_mode("Insert row/column", function(tables, direction)
			if direction == "up" or direction == "down" then
				tables.insert_row({ position = direction == "up" and "before" or "after", keep_cursor = true })
			else
				tables.paste_column({ paste_mode = direction == "left" and "before" or "after", keep_cursor = true })
			end
		end),
	},
	subtree_mode = {
		{
			"subtree",
			function(subtree)
				if not subtree.in_subtree() then
					return false
				end
				local actions =
					{ left = subtree.promote, right = subtree.demote, up = subtree.move_up, down = subtree.move_down }
				require("mdorg.hydra").start("Subtree", function(direction)
					actions[direction](1)
				end)
			end,
		},
	},
}

---Run an action on whatever is under the cursor
---@param name string key of `chains`
---@return boolean # false when no module enabled for the filetype had anything to do
function M.run(name)
	for _, handler in ipairs(M.chains[name]) do
		local module, handle = handler[1], handler[2]
		if Config.uses(module) and handle(require("mdorg." .. module)) ~= false then
			return true
		end
	end
	return false
end

---Whether any module of an action is enabled in a buffer
---@param name string
---@param buf integer
---@return boolean
function M.is_available(name, buf)
	return vim.iter(M.chains[name]):any(function(handler)
		return Config.uses(handler[1], buf)
	end)
end

-- require("mdorg.actions").dwim() etc., for any mapping system
return setmetatable(M, {
	__index = function(_, name)
		if not M.chains[name] then
			return nil
		end
		return function()
			return M.run(name)
		end
	end,
})
