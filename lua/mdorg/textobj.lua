-- evil-org's textobjects:
--   e: object: table cell (org also has links, bold, code etc.)
--   r: greater element: table (org also has list items, up to subtrees)
--   R: subtree
-- TODO: E, element: paragraph, table row, code block
local Config = require("mdorg.config")

local M = {}

---@type table<string, { [1]: mdorg.Module, [2]: string }[]> id -> modules and the kind to ask them for
local sources = {
	e = { { "table", "cell" } },
	r = { { "table", "table" } },
	R = { { "subtree", "subtree" } },
}

---Visually select a textobject, for `x` and `o` mappings
---@param id "e" | "r" | "R"
---@param ai_type "a" | "i"
---@return boolean # false when there's none at the cursor
function M.select(id, ai_type)
	for _, source in ipairs(sources[id]) do
		local module, kind = source[1], source[2]
		if Config.uses(module) and require("mdorg." .. module).select_textobject(kind, ai_type) then
			return true
		end
	end
	return false
end

---A textobject as a mini.ai spec: `custom_textobjects = { r = mini_ai_spec("r") }`
---@param id "e" | "r" | "R"
---@param fallback? any spec to use where there's no such object, e.g. the id's previous meaning
---@return fun(ai_type: "a"|"i", id: string, opts: table): any
function M.mini_ai_spec(id, fallback)
	return function(ai_type, mini_id, opts)
		for _, source in ipairs(sources[id]) do
			local module, kind = source[1], source[2]
			if Config.uses(module) then
				local spec = require("mdorg." .. module).mini_ai_spec(kind)(ai_type, mini_id, opts)
				if next(spec) then
					return spec
				end
			end
		end
		if vim.is_callable(fallback) then
			return fallback(ai_type, mini_id, opts)
		end
		return fallback or {}
	end
end

---Map the textobjects in a buffer
---@param buf integer
function M.map(buf)
	local descriptions = { e = "table cell", r = "table", R = "subtree" }
	for id, description in pairs(descriptions) do
		local available = vim.iter(sources[id]):any(function(source)
			return Config.uses(source[1], buf)
		end)
		for _, ai_type in ipairs(available and { "a", "i" } or {}) do
			vim.keymap.set({ "x", "o" }, ai_type .. id, function()
				if M.select(id, ai_type) or vim.fn.mode(1):sub(1, 2) ~= "no" then
					return
				end
				-- nothing selected: the operator would still run, `c` starting insert mode
				vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "in", false)
			end, { buffer = buf, desc = (ai_type == "a" and "around " or "inner ") .. description })
		end
	end
end

return M
