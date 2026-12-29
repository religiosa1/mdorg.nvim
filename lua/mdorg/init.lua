-- The org layer: context-dependent actions, textobjects and keys over the element modules
-- (mdorg.table, mdorg.subtree, mdorg.list, mdorg.link, mdorg.inline, mdorg.block). Those
-- don't depend on it, nor on each other: each can be required and set up alone.
local M = {}

---@param opts? mdorg.Config
function M.setup(opts)
	local Config = require("mdorg.config")
	Config.setup(opts)
	for _, module in ipairs({ "table", "subtree", "list", "link" }) do
		local filetypes = Config.filetypes_with(module)
		if #filetypes > 0 then
			local options = Config.options[module]
			if module == "table" then
				options = vim.tbl_extend("keep", options, { filetypes = filetypes })
			end
			require("mdorg." .. module).setup(options)
		end
	end

	local group = vim.api.nvim_create_augroup("mdorg", { clear = true })
	if not Config.options.keys then
		return
	end
	require("mdorg.keys").validate()
	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		pattern = vim.tbl_keys(Config.options.filetypes),
		callback = function(ev)
			require("mdorg.keys").attach(ev.buf)
		end,
	})
	-- set up after a file was opened
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and Config.options.filetypes[vim.bo[buf].filetype] then
			require("mdorg.keys").attach(buf)
		end
	end
end

return M
