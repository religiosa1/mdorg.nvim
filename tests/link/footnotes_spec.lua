local links = require("mdorg.link")

describe("footnotes", function()
	local notify, messages = vim.notify, {}
	before_each(function()
		messages = {}
		vim.notify = function(msg)
			table.insert(messages, msg)
		end
	end)
	after_each(function()
		vim.notify = notify
		vim.cmd("%bwipeout!")
	end)

	local function open(lines, row, col)
		vim.cmd("enew!")
		vim.bo.filetype = "markdown"
		vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
		vim.api.nvim_win_set_cursor(0, { row, col })
	end
	local function cursor()
		return vim.api.nvim_win_get_cursor(0)
	end
	local function get_buf()
		vim.cmd.stopinsert()
		return vim.api.nvim_buf_get_lines(0, 0, -1, false)
	end

	it("tells adjacent ones apart, and ignores the case and code", function()
		open({ "a[^1][^B] `[^b]`", "", "```", "[^b]: code", "```", "", "[^1]: word", "[^b]: two words" }, 1, 6)
		assert.is_true(links.follow_footnote())
		assert.same({ 8, 6 }, cursor())
		vim.api.nvim_win_set_cursor(0, { 1, 12 })
		assert.is_false(links.follow_footnote())
		vim.api.nvim_win_set_cursor(0, { 4, 1 })
		assert.is_false(links.follow_footnote())
	end)

	it("goes from a definition to the closest reference above, else below", function()
		open({ "a[^1]", "", "b[^1]", "", "[^1]: x", "", "c[^1]" }, 5, 6)
		links.follow_footnote()
		assert.same({ 3, 1 }, cursor())
		open({ "[^1]: x", "", "a[^1]", "", "b[^1]" }, 1, 0)
		links.follow_footnote()
		assert.same({ 3, 1 }, cursor())
	end)

	it("follows a reference in a definition", function()
		open({ "a[^1]", "", "[^1]: see[^2]", "[^2]: x" }, 3, 10)
		links.follow_footnote()
		assert.same({ 4, 6 }, cursor())
	end)

	it("tells when the other end is missing", function()
		open({ "a[^x]" }, 1, 2)
		assert.is_true(links.follow_footnote())
		assert.same({ "Footnote has no definition: x" }, messages)
	end)

	it("adds the definition missing for a reference", function()
		open({ "a[^Note] b" }, 1, 3)
		links.footnote()
		assert.same({ "a[^Note] b", "", "[^Note]: " }, get_buf())
	end)

	it("takes the smallest unused number and goes below the last definition", function()
		open({ "é b[^1] c[^3]", "", "[^1]: x", "[^3]: y", "", "" }, 1, 0)
		links.footnote()
		assert.same({ "é[^2] b[^1] c[^3]", "", "[^1]: x", "[^3]: y", "[^2]: ", "", "" }, get_buf())
	end)

	it("isn't added in code", function()
		open({ "`code`" }, 1, 2)
		assert.is_true(links.footnote())
		assert.same({ "`code`" }, get_buf())
		assert.same(1, #messages)
	end)
end)

describe("link motions", function()
	it("stop at links only", function()
		vim.cmd("enew!")
		vim.bo.filetype = "markdown"
		local lines = {
			"- [ ] a [x](y) [^1][^2] `[c](d)`",
			"- [-] ![i](p.png) [r][ref] <https://e.com> [[w|n]]",
			"",
			"```lua",
			"-- [c](d)",
			"```",
			"",
			"| [t](u) |",
			"| ------ |",
		}
		vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
		local expected = { { 1, 8 }, { 2, 18 }, { 2, 27 }, { 2, 43 }, { 8, 2 } }
		for _, position in ipairs(expected) do
			links.next_link(1)
			assert.same(position, vim.api.nvim_win_get_cursor(0))
		end
		links.prev_link(2)
		assert.same(expected[3], vim.api.nvim_win_get_cursor(0))
		links.prev_link(9)
		assert.same(expected[1], vim.api.nvim_win_get_cursor(0))
		vim.cmd("bwipeout!")
	end)
end)
