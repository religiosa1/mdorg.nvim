-- Textobjects over all modules. Expectations for "i" are evil-org's on the same documents.
local function open(text)
	require("mdorg").setup({ keys = true })
	vim.cmd("enew!")
	local lines = vim.split(text, "\n")
	for row, line in ipairs(lines) do
		local col = line:find("@", 1, true)
		if col then
			lines[row] = line:gsub("@", "")
			vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
			vim.bo.filetype = "markdown"
			vim.api.nvim_win_set_cursor(0, { row, col - 1 })
			return
		end
	end
	error("no cursor")
end

local function press(keys)
	vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

local function yank(text, keys)
	open(text)
	vim.fn.setreg("z", "")
	press('"z' .. keys)
	return vim.fn.getreg("z")
end

local function get_text()
	return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

local inline = "a **bo *i@t* ld** b"
local row = "| a | **b** x@ |\n| - | - |\n| c | |"
local list = "# H\n\n- one\n- two X\n  - k@id\n  - kid2\n- three\n\npara"
local code = "```lua\nlocal @x\nlocal y\n```\n\ntext"

describe("textobjects", function()
	after_each(function()
		vim.cmd("%bwipeout!")
	end)

	for _, case in ipairs({
		-- objects
		{ inline, "yie", "it" },
		{ inline, "yae", "*it* " },
		{ inline, "y2ie", "bo *it* ld" },
		{ "a ~~s@t~~ b", "yie", "st" },
		{ "a `` c@ ` `` b", "yie", " c ` " },
		{ "a [de@sc](url 't') b", "yie", "desc" },
		{ "a [desc](u@rl) b", "yae", "[desc](url) " },
		{ "a ![al@t](i.png)", "yie", "alt" },
		{ "a <https://e@.com> b", "yie", "https://e.com" },
		{ "a [[no@te]] b", "yie", "note" },
		{ "a [[note|al@ias]] b", "yie", "alias" },
		{ "a [[no@te|alias]] b", "yae", "[[note|alias]] " },
		{ "**two\nli@nes** x", "yie", "two\nlines" },
		{ row, "yie", "**b** x" },
		{ "| a | **b@** x |\n| - | - |", "yie", "b" },
		{ "| a | **b@** x |\n| - | - |", "y2ie", "**b** x" },
		-- elements
		{ "# c\n\npara @one\nline two\n\n\nnext", "yiE", "para one\nline two\n" },
		{ "# c\n\npara @one\nline two\n\n\nnext", "yaE", "para one\nline two\n\n\n" },
		{ row, "yaE", "| a | **b** x |\n" },
		{ row, "yiE", " a | **b** x |" },
		{ list, "yiE", "kid" },
		{ "- a\n- t@wo\n  more\n- c", "yaE", "two\n  more" },
		{ "- a\n  - b@b\n    - c\n\n> - q", "yiE", "bb" },
		{ code, "yiE", "local x\nlocal y\n" },
		{ code, "yaE", "```lua\nlocal x\nlocal y\n```\n\n" },
		{ "## T@itle ##\n\ntext", "yiE", "Title" },
		{ "## T@itle\n\ntext", "yaE", "## Title\n\n" },
		{ "T@itle\n===\ntext", "yiE", "Title" },
		{ "> quo@te\n> more\n\ntext", "yiE", "> quote\n> more\n" },
		-- greater elements
		{ list, "yir", "kid" },
		{ list, "yar", "  - kid\n" },
		{ list, "y2ir", "two X\n  - kid\n  - kid2" },
		{ list, "y2ar", "- two X\n  - kid\n  - kid2\n" },
		{ list, "y3ir", "- one\n- two X\n  - kid\n  - kid2\n- three\n" },
		{ list, "y3ar", "- one\n- two X\n  - kid\n  - kid2\n- three\n\n" },
		{ list, "y4ar", ((list .. "\n"):gsub("@", "")) },
		{ "- [ ] fo@o\n- [ ] bar", "yir", "foo" },
		{ "10. fo@o\n11. bar", "yir", "foo" },
		{ "- @a\n\n- b\n\nx", "yar", "- a\n\n" },
		{ "- a\n\n- @b\n\nx", "yar", "- b\n" },
		{ "- it\n\n  | a@ |\n  | - |\n- b", "yir", "  | a |\n  | - |\n" },
		{ "- it\n\n  | a@ |\n  | - |\n- b", "y2ir", "it\n\n  | a |\n  | - |" },
		{ "# A\n\nte@xt\n\n# B", "yir", "\ntext\n" },
	}) do
		it(("%s in %q"):format(case[2], case[1]), function()
			assert.same(case[3], yank(case[1], case[2]))
		end)
	end

	it("grow when repeated in visual mode", function()
		open(list)
		press('virir"zy')
		assert.same("two X\n  - kid\n  - kid2", vim.fn.getreg("z"))
		open(list)
		press('vararararar"zy')
		assert.same(((list .. "\n"):gsub("@", "")), vim.fn.getreg("z"))
		open("| a | **bo@** x |\n| - | - |")
		press('vieie"zy')
		assert.same("**bo** x", vim.fn.getreg("z"))
	end)

	it("change an empty item, heading or link text in place", function()
		open("- one\n- @")
		press("cirnew<Esc>")
		assert.same("- one\n- new", get_text())
		open("- [ ] @\n- b")
		press("cirnew<Esc>")
		assert.same("- [ ] new\n- b", get_text())
		open("text\n\n## @")
		press("ciEnew<Esc>")
		assert.same("text\n\n## new", get_text())
		open("[](ur@l)")
		press("cienew<Esc>")
		assert.same("[new](url)", get_text())
	end)

	it("cancel the operator when there's nothing", function()
		for text, keys in pairs({
			["plain t@ext"] = "cie",
			["a [ ]@ [x] b"] = "cie",
			["- @\n- b"] = "dir",
			["text\n@\ntext"] = "ciE",
			["```\n@```"] = "ciE",
		}) do
			open(text)
			press(keys)
			assert.same((text:gsub("@", "")), get_text())
			assert.same("n", vim.fn.mode())
		end
	end)

	it("use only the filetype's modules", function()
		open("**b@** x")
		require("mdorg").setup({ filetypes = { markdown = { "table" } } })
		assert.same({}, require("mdorg.textobj").regions("e", "i"))
		require("mdorg").setup()
		assert.same(1, #require("mdorg.textobj").regions("e", "i"))
	end)
end)
