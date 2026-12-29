local M = {}

---@alias mdorg.Module "table" | "subtree" | "list" | "link" | "inline" | "block"

---@class mdorg.Config
---@field filetypes? table<string, true|mdorg.Module[]|false> modules used per filetype, true for all of them
---@field keys? boolean|mdorg.KeysConfig map the preset in those filetypes, see `mdorg.keys`
---@field table? MarkdownTablePluginConfig
---@field subtree? MarkdownSubtreeConfig
---@field list? mdorg.ListConfig
---@field link? mdorg.LinkConfig

---@class mdorg.KeysConfig
---@field textobjects? boolean map ae/ie, aE/iE, ar/ir, aR/iR; false when mini.ai has them
---@field n? table<string, mdorg.Action|false> lhs -> action, over the preset; false unmaps
---@field i? table<string, mdorg.Action|false>
---@field x? table<string, mdorg.Action|false>
---@field o? table<string, mdorg.Action|false>

---@type mdorg.Config
M.defaults = {
	filetypes = { markdown = true },
	keys = false,
	table = {},
	subtree = {},
	list = {},
	link = {},
}

M.options = M.defaults

---@param opts? mdorg.Config
function M.setup(opts)
	M.options = vim.tbl_deep_extend("force", {}, M.defaults, opts or {})
end

---@param filetype string
---@param module mdorg.Module
---@return boolean
local function has_module(filetype, module)
	local modules = M.options.filetypes[filetype]
	return modules == true or (type(modules) == "table" and vim.tbl_contains(modules, module))
end

---Whether a module works in a buffer, by its filetype
---@param module mdorg.Module
---@param buf? integer default current
---@return boolean
function M.uses(module, buf)
	return has_module(vim.bo[buf or 0].filetype, module)
end

---Filetypes a module works in
---@param module mdorg.Module
---@return string[]
function M.filetypes_with(module)
	return vim.tbl_filter(function(filetype)
		return has_module(filetype, module)
	end, vim.tbl_keys(M.options.filetypes))
end

return M
