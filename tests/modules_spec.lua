-- Each element module has to stay usable alone: no mdorg requires outside its own directory,
-- except for the shared textobject geometry.
describe("element modules", function()
	local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h") .. "/lua/mdorg/"

	for _, module in ipairs({ "table", "subtree", "list", "link", "inline", "block" }) do
		it(module .. " requires nothing else from mdorg", function()
			local files = vim.fn.globpath(root .. module, "**/*.lua", false, true)
			assert.is_true(#files > 0)
			for _, file in ipairs(files) do
				for required in table.concat(vim.fn.readfile(file), "\n"):gmatch("[\"'](mdorg[%w_.-]*)[\"']%s*%)") do
					local allowed = required == "mdorg.region"
						or required == "mdorg." .. module
						or vim.startswith(required, "mdorg." .. module .. ".")
					assert.is_true(allowed, file .. " requires " .. required)
				end
			end
		end)
	end

	it("setup loads only the modules in use", function()
		for name in pairs(package.loaded) do
			if name:match("^mdorg") then
				package.loaded[name] = nil
			end
		end
		require("mdorg").setup({ filetypes = { markdown = { "subtree", "list" } } })
		assert.is_nil(package.loaded["mdorg.table"])
		assert.is_nil(package.loaded["mdorg.keys"])
		assert.is_not_nil(package.loaded["mdorg.subtree"])
		package.loaded["mdorg.config"] = nil
	end)
end)
