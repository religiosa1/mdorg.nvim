-- Optional key preset after doom emacs' org-mode and evil-org. Buffer-local; a key whose
-- action has nothing to do at the cursor falls back to its other mapping or native action.
local Actions = require("mdorg.actions")
local Config = require("mdorg.config")
local Multikey = require("mdorg.multikey")

local M = {}

---@alias mdorg.Action
---| string name of a `mdorg.actions` action
---| fun(): boolean? return false to fall back
---| { [1]: mdorg.Module, [2]: string, [3]?: any } module, its method and an argument for it

---@class mdorg.KeySpec
---@field [1] string modes, a letter each
---@field [2] string lhs
---@field [3] mdorg.Action
---@field [4] string description
---@field option? { [1]: mdorg.Module, [2]: string } not mapped when this option of a module is false

local CHECKBOXES, LINK_EDITING = { "list", "checkboxes" }, { "link", "editing" }

---@type mdorg.KeySpec[]
M.preset = {
	{ "n", "<CR>", "dwim", "Follow link or footnote, change table cell, toggle checkbox" },
	{ "i", "<CR>", "next_row", "Next table row" },
	{ "ni", "<Tab>", "next_cell", "Next table cell" },
	{ "ni", "<S-Tab>", "prev_cell", "Previous table cell" },
	{ "n", "o", "open_below", "Open line or table row below" },
	{ "n", "O", "open_above", "Open line or table row above" },
	{ "ni", "<C-CR>", "insert_below", "Insert table row or list item below" },
	{ "ni", "<C-S-CR>", "insert_above", "Insert table row or list item above" },
	{ "ni", "<M-CR>", "meta_return", "Insert list item or heading" },
	{ "ni", "<M-h>", "move_left", "Promote heading, outdent item, move column left" },
	{ "ni", "<M-l>", "move_right", "Demote heading, indent item, move column right" },
	{ "n", "<M-k>", "move_up", "Move subtree, list item or table row up" },
	{ "n", "<M-j>", "move_down", "Move subtree, list item or table row down" },
	{ "n", "<<", "promote_heading", "Promote heading" },
	{ "n", ">>", "demote_heading", "Demote heading" },
	{ "nxo", "gj", { "subtree", "next_sibling" }, "Next sibling heading" },
	{ "nxo", "gk", { "subtree", "prev_sibling" }, "Previous sibling heading" },
	{ "nxo", "]l", { "link", "next_link" }, "Next link" },
	{ "nxo", "[l", { "link", "prev_link" }, "Previous link" },

	{ "nx", "<localleader>x", { "list", "toggle_checkbox" }, "Toggle checkbox", option = CHECKBOXES },
	{ "nx", "<localleader>X", { "list", "toggle_checkbox_presence" }, "Add or remove checkbox", option = CHECKBOXES },
	{ "n", "<localleader>#", { "list", "update_statcookies" }, "Update statistics cookies", option = CHECKBOXES },

	{ "n", "<localleader>f", { "link", "footnote" }, "New footnote, or jump to its other end" },
	{ "n", "<localleader>ls", { "link", "store_link" }, "Store link", option = LINK_EDITING },
	{ "nx", "<localleader>ll", { "link", "insert_link" }, "Insert or change link", option = LINK_EDITING },
	{ "n", "<localleader>lS", { "link", "insert_last_link" }, "Insert last stored link", option = LINK_EDITING },
	{ "n", "<localleader>ld", { "link", "remove_link" }, "Remove link, keep its text", option = LINK_EDITING },
	{ "n", "<localleader>I", { "link", "create_id" }, "Add an ID", option = LINK_EDITING },
	{ "n", "<localleader>-", "cycle_bullet", "Cycle list bullet, or toggle item" },
	{ "x", "<localleader>-", { "list", "toggle_item" }, "Toggle list item" },
	{ "nx", "<localleader>i", { "list", "toggle_item" }, "Toggle list item" },
	{ "nx", "<localleader>h", "toggle_heading", "Toggle heading" },
	{ "nx", "<localleader>*", "toggle_heading", "Toggle heading" },
	{ "nx", "<localleader>C", { "block", "wrap_in_code_block" }, "Wrap in a code block" },

	{ "n", "<localleader>sh", { "subtree", "promote" }, "Promote subtree" },
	{ "n", "<localleader>sl", { "subtree", "demote" }, "Demote subtree" },
	{ "n", "<localleader>sk", { "subtree", "move_up" }, "Move subtree up" },
	{ "n", "<localleader>sj", { "subtree", "move_down" }, "Move subtree down" },
	{ "n", "<localleader>sm", "subtree_mode", "Promote/demote/move mode (hjkl)" },
	{ "n", "<localleader>sd", { "subtree", "delete" }, "Delete subtree" },
	{ "n", "<localleader>sx", { "subtree", "delete", { register = "_" } }, "Delete subtree into a black hole" },
	{ "n", "<localleader>sr", { "subtree", "refile" }, "Refile subtree in buffer" },
	{ "n", "<localleader>sR", { "subtree", "refile", { scope = "dir" } }, "Refile subtree in project" },

	{ "n", "<localleader>ba", { "table", "align" }, "Align table" },
	{ "nx", "<localleader>bb", { "table", "blank_cell" }, "Blank cell" },
	{ "nx", "<localleader>bc", { "table", "create_or_convert" }, "Create or convert to a table" },
	{ "nx", "<localleader>bj", { "table", "convert_under_cursor" }, "Convert text under cursor" },
	{
		"nx",
		"<localleader>bJ",
		{ "table", "convert_under_cursor", { blank_header = true } },
		"Convert text under cursor, blank header",
	},
	{ "n", "<localleader>bm", "table_move_mode", "Move row/column mode (hjkl)" },
	{ "n", "<localleader>bM", "cell_move_mode", "Move cell mode (hjkl)" },
	{ "nx", "<localleader>bdc", { "table", "delete_column", { to_reg = true } }, "Delete column" },
	{ "nx", "<localleader>bxc", { "table", "delete_column" }, "Delete column into a black hole" },
	{ "n", "<localleader>bii", "table_insert_mode", "Insert row/column mode (hjkl)" },
	{ "n", "<localleader>biC", { "table", "paste_column", { paste_mode = "before" } }, "Insert column before" },
	{ "n", "<localleader>bic", { "table", "paste_column", { paste_mode = "after" } }, "Insert column after" },
	{ "n", "<localleader>biR", { "table", "insert_row", { position = "before" } }, "Insert row before" },
	{ "n", "<localleader>bir", { "table", "insert_row", { position = "after" } }, "Insert row after" },
	{
		"n",
		"<localleader>bP",
		{ "table", "paste_column", { paste_mode = "before", from_reg = true } },
		"Paste column before",
	},
	{
		"n",
		"<localleader>bp",
		{ "table", "paste_column", { paste_mode = "after", from_reg = true } },
		"Paste column after",
	},
	{ "nx", "<localleader>by", { "table", "yank_converted", { direction = "to_tsv" } }, "Yank as TSV" },
	{
		"nx",
		"<localleader>bY",
		{ "table", "yank_converted", { direction = "to_tsv", skip_header = true } },
		"Yank as TSV without header",
	},
	{ "nx", "<localleader>bsa", { "table", "sort", { method = "alpha" } }, "Sort by column, alphabetic" },
	{ "nx", "<localleader>bsA", { "table", "sort", { method = "alpha", reverse = true } }, "Same, reversed" },
	{ "nx", "<localleader>bsn", { "table", "sort", { method = "numeric" } }, "Sort by column, numeric" },
	{ "nx", "<localleader>bsN", { "table", "sort", { method = "numeric", reverse = true } }, "Same, reversed" },
	{ "nx", "<localleader>bst", { "table", "sort", { method = "time" } }, "Sort by column, time" },
	{ "nx", "<localleader>bsT", { "table", "sort", { method = "time", reverse = true } }, "Same, reversed" },
	{ "nx", "<localleader>bet", { "table", "convert_table", { direction = "to_tsv" } }, "Table to TSV" },
	{
		"nx",
		"<localleader>beT",
		{ "table", "convert_table", { direction = "to_tsv", skip_header = true } },
		"Table to TSV without header",
	},
	{ "nx", "<localleader>beb", { "table", "convert_table", { direction = "to_box" } }, "Table to box-drawing table" },
}

---@type { [1]: string, [2]: string, [3]: mdorg.Module, option?: { [1]: mdorg.Module, [2]: string } }[]
local groups = {
	{ "<localleader>l", "links", "link", option = LINK_EDITING },
	{ "<localleader>s", "subtree", "subtree" },
	{ "<localleader>b", "table", "table" },
	{ "<localleader>bi", "insert", "table" },
	{ "<localleader>bd", "delete", "table" },
	{ "<localleader>bx", "delete into _", "table" },
	{ "<localleader>bs", "sort", "table" },
	{ "<localleader>be", "export", "table" },
}

---@param spec { option?: { [1]: mdorg.Module, [2]: string } }
---@return boolean # false for what's turned off in the options
local function is_enabled(spec)
	local option = spec.option
	return not option or Config.options[option[1]][option[2]] ~= false
end

---The preset with the user's overrides applied
---@return table<string, table<string, { action: mdorg.Action, desc: string }>> maps mode -> lhs -> action
local function resolve()
	local maps = {}
	for _, spec in ipairs(M.preset) do
		if is_enabled(spec) then
			for mode in spec[1]:gmatch(".") do
				maps[mode] = maps[mode] or {}
				maps[mode][Multikey.normalize(spec[2])] = { action = spec[3], desc = spec[4] }
			end
		end
	end
	local overrides = Config.options.keys
	for _, mode in ipairs(type(overrides) == "table" and { "n", "i", "x", "o" } or {}) do
		for lhs, action in pairs(overrides[mode] or {}) do
			maps[mode] = maps[mode] or {}
			local desc = type(action) == "string" and action:gsub("_", " ") or "mdorg"
			maps[mode][Multikey.normalize(lhs)] = action and { action = action, desc = desc } or nil
		end
	end
	return maps
end

---Error on a misspelled action name in the user's keys
function M.validate()
	for mode, by_lhs in pairs(resolve()) do
		for lhs, map in pairs(by_lhs) do
			if type(map.action) == "string" and not Actions.chains[map.action] then
				error(("mdorg: unknown action %q for %s in keys.%s"):format(map.action, lhs, mode), 0)
			end
		end
	end
end

---@param action mdorg.Action
---@param buf integer
---@return boolean
local function is_available(action, buf)
	if type(action) == "string" then
		return Actions.is_available(action, buf)
	end
	return type(action) == "function" or Config.uses(action[1], buf)
end

---@param action mdorg.Action
---@return boolean?
local function run(action)
	if type(action) == "string" then
		return Actions.run(action)
	elseif type(action) == "function" then
		return action()
	end
	return require("mdorg." .. action[1])[action[2]](action[3])
end

---@param lhs string normalized
---@return boolean
local function has_leader(lhs)
	for _, leader in ipairs({ "<leader>", "<localleader>" }) do
		if vim.startswith(lhs, Multikey.normalize(leader)) then
			return true
		end
	end
	return false
end

---Map the keys in a buffer, once
---@param buf integer
function M.attach(buf)
	-- a buffer may change its filetype: add only the keys it doesn't have yet
	local attached = vim.b[buf].mdorg_keys or { filetypes = {}, keys = {} }
	local filetype = vim.bo[buf].filetype
	if attached.filetypes[filetype] then
		return
	end
	attached.filetypes[filetype] = true

	for mode, by_lhs in pairs(resolve()) do
		for lhs, map in pairs(by_lhs) do
			local action, desc = map.action, map.desc
			if not attached.keys[mode .. lhs] and is_available(action, buf) then
				attached.keys[mode .. lhs] = true
				-- these have no usual meaning to fall back to
				if has_leader(lhs) then
					vim.keymap.set(mode, lhs, function()
						if run(action) == false then
							vim.notify(desc .. ": nothing to do here", vim.log.levels.WARN, { title = "mdorg" })
						end
					end, { buffer = buf, desc = desc })
				else
					Multikey.set(mode, lhs, function()
						return run(action)
					end, { buffer = buf, desc = desc })
				end
			end
		end
	end

	vim.b[buf].mdorg_keys = attached

	local options = Config.options.keys
	if type(options) ~= "table" or options.textobjects ~= false then
		require("mdorg.textobj").map(buf)
	end

	local has_which_key, which_key = pcall(require, "which-key")
	if has_which_key then
		for _, group in ipairs(groups) do
			if is_enabled(group) and Config.uses(group[3], buf) then
				which_key.add({ { group[1], group = group[2], buffer = buf } })
			end
		end
	end
end

return M
