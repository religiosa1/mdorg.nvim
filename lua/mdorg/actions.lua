-- What an org key does depends on what's under the cursor. Each action here is a chain of
-- element handlers: the first one that doesn't return false has handled it. When all of them
-- pass, the action returns false too, so that its key can do what it usually does.
local Config = require("mdorg.config")

local M = {}

---@alias mdorg.Handler { [1]: mdorg.Module, [2]: fun(): boolean? }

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
		function()
			local tables = require("mdorg.table")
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
		function()
			local tables = require("mdorg.table")
			return tables[method]({ align = tables.realign_allowed() })
		end,
	}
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
			if direction == "up" or direction == "down" then
				tables.move_row(direction)
			else
				tables.move_column(direction)
			end
		end
	end)
end

---@param method string
---@return mdorg.Handler
local function on_heading(method)
	return {
		"subtree",
		function()
			local subtree = require("mdorg.subtree")
			return subtree.is_heading() and subtree[method]()
		end,
	}
end

---@param direction "indent" | "outdent"
---@return mdorg.Handler
local function list_level(direction)
	return {
		"list",
		function()
			return require("mdorg.list").change_level(direction)
		end,
	}
end

---@param direction "up" | "down"
---@return mdorg.Handler
local function list_move(direction)
	return {
		"list",
		function()
			return require("mdorg.list").move_item(direction, get_count())
		end,
	}
end

---@param position "before" | "after"
---@return mdorg.Handler
local function insert_row(position)
	return {
		"table",
		function()
			return require("mdorg.table").insert_row({ position = position, insert = true, count = get_count() })
		end,
	}
end

---@param direction "above" | "below"
---@return mdorg.Handler
local function insert_item(direction)
	return {
		"list",
		function()
			return require("mdorg.list").insert_item(direction, get_count())
		end,
	}
end

---@param position "before" | "after"
---@return mdorg.Handler
local function open_row(position)
	return table_edit(function(tables)
		return tables.insert_row({ position = position, insert = true })
	end)
end

---@param label string
---@param action fun(tables: table, direction: Direction)
---@return mdorg.Handler
local function table_mode(label, action)
	return {
		"table",
		function()
			local tables = require("mdorg.table")
			if not tables.in_table() then
				return false
			end
			require("mdorg.hydra").start(label, function(direction)
				action(tables, direction)
			end)
		end,
	}
end

---@type table<string, mdorg.Handler[]>
M.chains = {
	-- org-open-at-point / doom's RET: follow the link, or type a new value into the cell
	dwim = {
		{
			"link",
			function()
				return require("mdorg.link").follow()
			end,
		},
		table_edit(function(tables)
			return tables.blank_cell({ insert = true })
		end),
	},
	next_row = { table_nav("next_row") },
	next_cell = { table_nav("next_cell") },
	prev_cell = { table_nav("prev_cell") },
	-- vim's o/O, where they'd break a table
	open_below = { open_row("after") },
	open_above = { open_row("before") },
	-- doom's C-RET / C-S-RET
	insert_below = { insert_row("after"), insert_item("below") },
	insert_above = { insert_row("before"), insert_item("above") },
	-- org-meta-return, respecting content as in doom
	meta_return = {
		{
			"list",
			function()
				return require("mdorg.list").insert_item_at_cursor(get_count())
			end,
		},
		{
			"subtree",
			function()
				return require("mdorg.subtree").insert_heading()
			end,
		},
	},
	-- org's M-arrows
	move_left = { table_move("left"), on_heading("promote_heading"), list_level("outdent") },
	move_right = { table_move("right"), on_heading("demote_heading"), list_level("indent") },
	move_up = { table_move("up"), on_heading("move_up"), list_move("up") },
	move_down = { table_move("down"), on_heading("move_down"), list_move("down") },
	promote_heading = { on_heading("promote_heading") },
	demote_heading = { on_heading("demote_heading") },
	-- hjkl modes, see mdorg.hydra
	table_move_mode = {
		table_mode("Move row/column", function(tables, direction)
			if direction == "up" or direction == "down" then
				tables.move_row(direction)
			else
				tables.move_column(direction)
			end
		end),
	},
	cell_move_mode = {
		{
			"table",
			function()
				local tables = require("mdorg.table")
				if not tables.in_table() then
					return false
				end
				-- carry the cell: the table ends up with just origin and target swapped
				local carry = {}
				require("mdorg.hydra").start("Move cell", function(direction)
					tables.move_cell(direction, carry)
				end)
			end,
		},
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
			function()
				local subtree = require("mdorg.subtree")
				if not subtree.in_subtree() then
					return false
				end
				local actions =
					{ left = subtree.promote, right = subtree.demote, up = subtree.move_up, down = subtree.move_down }
				require("mdorg.hydra").start("Subtree", function(direction)
					actions[direction]()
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
		if Config.uses(module) and handle() ~= false then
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
