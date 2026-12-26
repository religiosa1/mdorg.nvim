-- evil-org's textobjects:
--   e: object: link, code, bold, italic etc., table cell
--   E: element: paragraph, heading, code block, table row
--   r: greater element: table, list item, list, subtree
--   R: subtree
-- They nest: a count, or repeating one in visual mode, selects the enclosing ones.
local Config = require("mdorg.config")
local Region = require("mdorg.region")

local M = {}

---@alias mdorg.TextobjectId "e" | "E" | "r" | "R"

---@type table<mdorg.TextobjectId, { [1]: mdorg.Module, [2]: string }[]> modules and the kind to ask them for
local sources = {
	e = { { "inline", "markup" }, { "table", "cell" } },
	E = { { "block", "block" }, { "table", "row" } },
	r = { { "table", "table" }, { "list", "item" }, { "subtree", "subtree" } },
	R = { { "subtree", "subtree" } },
}

---@param method "regions" | "other_regions"
---@param id mdorg.TextobjectId
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
local function collect(method, id, ai_type)
	local regions = {}
	for _, source in ipairs(sources[id]) do
		local module, kind = source[1], source[2]
		local get_regions = Config.uses(module) and require("mdorg." .. module)[method]
		if get_regions then
			vim.list_extend(regions, get_regions(kind, ai_type))
		end
	end
	return regions
end

---Regions of a textobject around the cursor from all modules, innermost first
---@param id mdorg.TextobjectId
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
function M.regions(id, ai_type)
	return Region.sort_nested(collect("regions", id, ai_type))
end

---Visually select a textobject, for `x` and `o` mappings
---@param id mdorg.TextobjectId
---@param ai_type mdorg.TextobjectType
---@return boolean # false when there's none at the cursor
function M.select(id, ai_type)
	return Region.select(M.regions(id, ai_type))
end

---A textobject as a mini.ai spec: `custom_textobjects = { r = mini_ai_spec("r") }`
---@param id mdorg.TextobjectId
---@param fallback? any spec to use where there's no such object, e.g. the id's previous meaning
---@return fun(ai_type: mdorg.TextobjectType, id: string, opts: table): any
function M.mini_ai_spec(id, fallback)
	local get_spec = Region.mini_ai_spec(function(ai_type)
		return M.regions(id, ai_type)
	end, function(ai_type)
		return collect("other_regions", id, ai_type)
	end)
	return function(ai_type, mini_id, opts)
		local spec = get_spec(ai_type, mini_id, opts)
		if next(spec) then
			return spec
		elseif vim.is_callable(fallback) then
			return fallback(ai_type, mini_id, opts)
		end
		return fallback or {}
	end
end

---Map the textobjects in a buffer
---@param buf integer
function M.map(buf)
	local descriptions = {
		e = "link, markup or table cell",
		E = "paragraph, block or table row",
		r = "table, list item or subtree",
		R = "subtree",
	}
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
