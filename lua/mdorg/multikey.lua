-- Emacs-style key dispatch: several handlers share one lhs; each can opt out by returning
-- false and hand the key to the next one, finally to the mapping the key would have
-- without multikey, or its native action.
-- Order: higher priority first; on ties buffer-local before global, then newest first.
-- Usable on its own, needs nothing else from mdorg.
local M = {}

local DEFAULT_PRIORITY = 5

---@class mdorg.multikey.Ctx
---@field mode string
---@field lhs string
---@field buf integer

---@alias mdorg.multikey.Handler fun(ctx: mdorg.multikey.Ctx): boolean? false opts out

---@class mdorg.multikey.Entry
---@field handler mdorg.multikey.Handler
---@field priority integer
---@field buf? integer nil for global
---@field seq integer

---@type table<string, table<string, mdorg.multikey.Entry[]>> mode -> lhs -> sorted entries
local registry = {}
---@type table<integer|"global", table<string, table|false>> scope -> mode .. lhs -> the mapping
---multikey replaced there, false if there was none; nil where multikey has no mapping
local replaced = {}
local seq = 0

local function precedes(a, b)
	if a.priority ~= b.priority then
		return a.priority > b.priority
	end
	if (a.buf == nil) ~= (b.buf == nil) then
		return a.buf ~= nil
	end
	return a.seq > b.seq
end

---One spelling per key: "<tab>" and "<Tab>" share an entry list
---@param lhs string
---@return string
function M.normalize(lhs)
	lhs = lhs:gsub("<[^<>]*[lL]eader>", function(key)
		local leaders = { ["<leader>"] = vim.g.mapleader, ["<localleader>"] = vim.g.maplocalleader }
		return leaders[key:lower()] or "\\"
	end)
	return vim.fn.keytrans(vim.keycode(lhs))
end

---@param maps vim.api.keyset.get_keymap[]
---@param lhs string normalized
---@return vim.api.keyset.get_keymap?
local function find_map(maps, lhs)
	for _, map in ipairs(maps) do
		if vim.fn.keytrans(vim.keycode(map.lhs)) == lhs then
			return map
		end
	end
end

---@param mode string
---@param lhs string
---@param buf integer
local function fallback(mode, lhs, buf)
	local count = (mode == "n" or mode == "x") and vim.v.count > 0 and tostring(vim.v.count) or ""
	local map = replaced[buf] and replaced[buf][mode .. lhs]
	if not map then
		local global = replaced.global and replaced.global[mode .. lhs]
		if global == nil then -- not ours: looked up now, as it may be newer than our buffer-local one
			global = find_map(vim.api.nvim_get_keymap(mode), lhs)
		end
		map = global
	end
	if map and map.callback and map.expr ~= 1 then
		return map.callback()
	end
	local keys, remap = vim.keycode(lhs), false -- no remap, or we'd recurse into ourselves
	local alt_key = mode == "i" and lhs:match("^<M%-(.+)>$")
	if alt_key and not map then
		-- typed unmapped, insert mode takes <M-x> as <Esc>x; fed it would insert x
		keys = vim.keycode("<Esc>" .. (#alt_key == 1 and alt_key or "<" .. alt_key .. ">"))
	end
	if map then
		keys, remap = map.rhs and vim.keycode(map.rhs) or "", map.noremap ~= 1
		if map.expr == 1 then
			if map.callback then
				keys = map.callback()
			else
				keys = vim.api.nvim_eval(map.rhs)
			end
			if type(keys) ~= "string" then
				return -- it did its work itself, like completion plugins' mappings
			end
			keys = map.replace_keycodes == 1 and vim.keycode(keys) or keys
		end
	end
	if mode == "i" and lhs == "<CR>" and not map and vim.fn.pumvisible() == 0 then
		-- a fed <CR> doesn't expand abbreviations as a typed one does, <C-]> does only that
		keys = vim.keycode("<C-]>") .. keys
	end
	-- "i": run before any keys already typed ahead
	vim.api.nvim_feedkeys(count .. keys, remap and "im" or "in", false)
end

local function dispatch(mode, lhs)
	local buf = vim.api.nvim_get_current_buf()
	for _, entry in ipairs(registry[mode][lhs]) do
		if entry.buf == nil or entry.buf == buf then
			if entry.handler({ mode = mode, lhs = lhs, buf = buf }) ~= false then
				return
			end
		end
	end
	fallback(mode, lhs, buf)
end

---@param buf integer
---@param mode? string only for this mode and lhs
---@param lhs? string
local function forget_buffer(buf, mode, lhs)
	for entry_mode, by_lhs in pairs(registry) do
		for entry_lhs, entries in pairs(by_lhs) do
			if not mode or (entry_mode == mode and entry_lhs == lhs) then
				for i = #entries, 1, -1 do
					if entries[i].buf == buf then
						table.remove(entries, i)
					end
				end
			end
		end
	end
	if not mode then
		replaced[buf] = nil
	end
end

vim.api.nvim_create_autocmd("BufWipeout", {
	group = vim.api.nvim_create_augroup("mdorg-multikey", { clear = true }),
	callback = function(ev)
		forget_buffer(ev.buf)
	end,
})

---@class mdorg.multikey.Opts
---@field buffer? boolean|integer true/0 for the current buffer
---@field priority? integer higher runs first, default 5
---@field desc? string

---@param mode string|string[]
---@param lhs string
---@param handler mdorg.multikey.Handler
---@param opts? mdorg.multikey.Opts
function M.set(mode, lhs, handler, opts)
	opts = opts or {}
	lhs = M.normalize(lhs)
	local buf = opts.buffer
	if buf == true or buf == 0 then
		buf = vim.api.nvim_get_current_buf()
	elseif buf == false then
		buf = nil
	end
	---@cast buf integer?
	local scope = buf or "global"

	-- re-running an ftplugin (:e!) adds the same handler again; harmless since it
	-- shadows its twin, add an id-based replace if the lists ever grow noticeably.
	local modes = type(mode) == "string" and { mode } or mode
	---@cast modes string[]
	for _, m in ipairs(modes) do
		registry[m] = registry[m] or {}
		registry[m][lhs] = registry[m][lhs] or {}
		replaced[scope] = replaced[scope] or {}

		local maps = buf and vim.api.nvim_buf_get_keymap(buf, m) or vim.api.nvim_get_keymap(m)
		local current = find_map(maps, lhs)
		local mapped = replaced[scope][m .. lhs] ~= nil
		if buf and mapped and not current then
			-- :bdelete dropped the buffer's mappings, and it was opened again
			forget_buffer(buf, m, lhs)
			mapped = false
		end
		if not mapped then
			replaced[scope][m .. lhs] = current or false
			vim.keymap.set(m, lhs, function()
				dispatch(m, lhs)
			end, { buffer = buf, desc = opts.desc or ("Multikey " .. lhs) })
		end

		seq = seq + 1
		local entries = registry[m][lhs]
		table.insert(entries, { handler = handler, priority = opts.priority or DEFAULT_PRIORITY, buf = buf, seq = seq })
		table.sort(entries, precedes)
	end
end

return M
