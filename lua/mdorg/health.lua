local M = {}

function M.check()
	vim.health.start("mdorg")

	if vim.fn.has("nvim-0.13.0") == 1 then
		vim.health.ok("Neovim version is compatible")
	else
		vim.health.error("Neovim 0.13.0+ is required", { "Upgrade Neovim" })
	end

	for _, lang in ipairs({ "markdown", "markdown_inline" }) do
		local ok, res = pcall(vim.treesitter.language.add, lang)
		if ok and res then
			vim.health.ok(lang .. " treesitter parser installed")
		else
			vim.health.error(lang .. " treesitter parser missing", { "It ships with Neovim; check your runtimepath" })
		end
	end
end

return M
