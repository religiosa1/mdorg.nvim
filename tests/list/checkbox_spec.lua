local lists = require("mdorg.list")

describe("checkboxes", function()
	local notify, messages = vim.notify, nil

	before_each(function()
		messages = {}
		vim.notify = function(message)
			table.insert(messages, message)
		end
	end)

	after_each(function()
		vim.notify = notify
		lists.setup()
		vim.cmd.stopinsert()
		vim.cmd("%bwipeout!")
	end)

	--- "|" marks the cursor
	local function set_buffer(text)
		vim.cmd.enew()
		vim.bo.filetype = "markdown"
		local lines = vim.split(text, "\n")
		local cursor
		for row, line in ipairs(lines) do
			local col = line:find("|", 1, true)
			if col then
				cursor = { row, col - 1 }
				lines[row] = line:gsub("|", "")
			end
		end
		vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
		vim.api.nvim_win_set_cursor(0, cursor)
	end

	local function get_text()
		return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
	end

	-- expectations are what org 9.8 does, unless markdown-specific
	for _, case in ipairs({
		{ "checks", "- [ ] a|", "- [x] a" },
		{ "unchecks", "- [x] a|", "- [ ] a" },
		{ "unchecks an uppercase one", "- [X] a|", "- [ ] a" },
		{ "checks a partial one", "- [-] a|", "- [x] a" },
		{ "numbered and quoted", "> 1. [ ] a|", "> 1. [x] a" },
		{ "without text", "- [ ]|", "- [x]" },
		{ "from a continuation line", "- [ ] a\n  co|nt", "- [x] a\n  cont" },
		{
			"updates parents and cookies",
			"# H [/] [%]\n\n- [ ] p [/]\n  - [ ] a|\n  - [ ] b\n- [ ] q",
			"# H [0/2] [0%]\n\n- [-] p [1/2]\n  - [x] a\n  - [ ] b\n- [ ] q",
		},
		{
			"below a heading in the item",
			"- [ ] p [/]\n\n  ## Steps\n\n  - [ ] a|\n  - [x] b",
			"- [x] p [2/2]\n\n  ## Steps\n\n  - [x] a\n  - [x] b",
		},
		{
			"below a heading in a block quote",
			"[/]\n\n> # Q [/]\n>\n> - [ ] a|\n> - [x] b",
			"[0/0]\n\n> # Q [2/2]\n>\n> - [x] a\n> - [x] b",
		},
		{ "the last child", "- [-] p\n  - [ ] a|\n  - [X] b", "- [x] p\n  - [x] a\n  - [X] b" },
		{
			"grandparents",
			"- [ ] g\n  - [ ] p\n    - [ ] a|\n  - [ ] q",
			"- [-] g\n  - [x] p\n    - [x] a\n  - [ ] q",
		},
		{ "stops at a parent without a box", "- [ ] p\n  - mid\n    - [ ] a|", "- [ ] p\n  - mid\n    - [x] a" },
		{
			"all below a heading",
			"# H| [/]\n\n- [ ] a\n  - [x] k\n- [x] b\n- c\n\n## Sub\n\n- [ ] d",
			"# H [2/2]\n\n- [x] a\n  - [x] k\n- [x] b\n- c\n\n## Sub\n\n- [ ] d",
		},
	}) do
		local name, before, after = unpack(case)
		it("toggles: " .. name, function()
			set_buffer(before)
			assert.is_true(lists.toggle_checkbox())
			assert.are.equal(after, get_text())
			assert.are.same({}, messages)
		end)
	end

	it('toggles a parent only through its children with "deny"', function()
		lists.setup({ on_parent_toggle = "deny" })
		set_buffer("- [ ] p|\n  - [ ] a\n  - [ ] b")
		assert.is_true(lists.toggle_checkbox())
		assert.are.equal("- [ ] p\n  - [ ] a\n  - [ ] b", get_text())
		assert.are.equal(1, #messages)
	end)

	it("toggles the children too", function()
		set_buffer("- [-] p|\n  - [x] a\n  - b\n    - [ ] k\n  - [ ] c")
		lists.toggle_checkbox()
		assert.are.equal("- [x] p\n  - [x] a\n  - b\n    - [x] k\n  - [x] c", get_text())
		lists.toggle_checkbox()
		assert.are.equal("- [ ] p\n  - [ ] a\n  - b\n    - [ ] k\n  - [ ] c", get_text())
	end)

	it("toggles the selection to the opposite of the first one", function()
		set_buffer("- a|\n- [ ] b\n- [x] c\n- [ ] d")
		vim.cmd("normal! Vjj")
		assert.is_true(lists.toggle_checkbox())
		assert.are.equal("- a\n- [x] b\n- [x] c\n- [ ] d", get_text())
		assert.are.equal("n", vim.fn.mode())
	end)

	it("updates the cookies of every section in the selection", function()
		set_buffer("# A [/]\n\n- [ ] a|\n\n# B [/]\n\n- [ ] b\n\n# C [/]\n\n- [x] c")
		vim.cmd("normal! V4j")
		lists.toggle_checkbox()
		assert.are.equal("# A [1/1]\n\n- [x] a\n\n# B [1/1]\n\n- [x] b\n\n# C [/]\n\n- [x] c", get_text())
	end)

	it("toggles the children of a selected parent", function()
		set_buffer("- [ ] p|\n  - [ ] a")
		vim.cmd("normal! V")
		lists.toggle_checkbox()
		assert.are.equal("- [x] p\n  - [x] a", get_text())
		assert.are.same({}, messages)
	end)

	it('tells why a selected parent stays with "deny"', function()
		lists.setup({ on_parent_toggle = "deny" })
		set_buffer("- [ ] p|\n  - [ ] a")
		vim.cmd("normal! V")
		lists.toggle_checkbox()
		assert.are.equal("- [ ] p\n  - [ ] a", get_text())
		assert.are.equal(1, #messages)
	end)

	it("updates cookies in a filetype not registered as markdown", function()
		set_buffer("# H [/]\n\n- [ ] a|")
		vim.bo.filetype = "mdorg_unregistered"
		lists.toggle_checkbox()
		assert.are.equal("# H [1/1]\n\n- [x] a", get_text())
	end)

	describe('with "ignore"', function()
		before_each(function()
			lists.setup({ on_parent_toggle = "ignore" })
		end)

		for _, case in ipairs({
			{
				"sets only the parent, and what's above it",
				"- [ ] g [/]\n  - [ ] p| [/]\n    - [ ] a",
				"- [x] g [1/1]\n  - [x] p [0/1]\n    - [ ] a",
			},
			{
				"keeps a parent when its siblings change",
				"- [x] p\n  - [ ] a\n- [ ] q|\n  - [ ] b",
				"- [x] p\n  - [ ] a\n- [x] q\n  - [ ] b",
			},
			{
				"updates a parent when its children change",
				"- [x] p\n  - [ ] a|\n  - [ ] b\n- [x] q\n  - [ ] c",
				"- [-] p\n  - [x] a\n  - [ ] b\n- [x] q\n  - [ ] c",
			},
			{
				"updates grandparents",
				"- [ ] g\n  - [ ] p\n    - [ ] a|\n  - [x] q\n    - [ ] b",
				"- [x] g\n  - [x] p\n    - [x] a\n  - [x] q\n    - [ ] b",
			},
			{ "stops at a parent without a box", "- [x] g\n  - p\n    - [ ] a|", "- [x] g\n  - p\n    - [x] a" },
		}) do
			local name, before, after = unpack(case)
			it(name, function()
				set_buffer(before)
				assert.is_true(lists.toggle_checkbox())
				assert.are.equal(after, get_text())
				assert.are.same({}, messages)
			end)
		end

		it("sets a parent selected with a child that stays as it was", function()
			set_buffer("- [ ] p|\n  - [x] a\n  - [ ] b")
			vim.cmd("normal! Vj")
			lists.toggle_checkbox()
			assert.are.equal("- [x] p\n  - [x] a\n  - [ ] b", get_text())
		end)

		it("updates all levels above a selection", function()
			set_buffer("- [ ] g\n  - [ ] p\n    - [ ] a|\n  - [ ] q\n    - [ ] b")
			vim.cmd("normal! Vjj")
			lists.toggle_checkbox()
			assert.are.equal("- [x] g\n  - [x] p\n    - [x] a\n  - [x] q\n    - [x] b", get_text())
		end)

		it("updates the parent of a new item", function()
			set_buffer("- [x] p\n  - [x] a|\n- [x] q\n  - [ ] b")
			lists.insert_item("below")
			assert.are.equal("- [-] p\n  - [x] a\n  - [ ] \n- [x] q\n  - [ ] b", get_text())
		end)
	end)

	it("toggles children below a heading in the item", function()
		set_buffer("- [ ] p|\n\n  ## Steps\n\n  - [ ] a")
		lists.toggle_checkbox()
		assert.are.equal("- [x] p\n\n  ## Steps\n\n  - [x] a", get_text())
	end)

	for _, before in ipairs({ "plain|", "- a|", "- [>] a|", "```\n- [ ] a|\n```", "# h|\n\n- a" }) do
		it("has nothing to toggle in " .. vim.inspect(before), function()
			set_buffer(before)
			assert.is_false(lists.toggle_checkbox())
			assert.are.equal((before:gsub("|", "")), get_text())
		end)
	end

	for _, case in ipairs({
		{ "- [ ] a\n  co|nt", true },
		{ "- [ ] a\n\n  second| paragraph", true },
		{ "- [ ] a\n\n  ## h\n\n  te|xt", true },
		{ "- [ ] a\n\n  ```\n  co|de\n  ```", false },
		{ "- [ ] a\n|\n- [ ] b", false },
		{ "# h|\n\n- [ ] a", false },
	}) do
		it(("text_only is %s in %q"):format(case[2], case[1]), function()
			set_buffer(case[1])
			assert.are.equal(case[2], lists.toggle_checkbox({ text_only = true }))
		end)
	end

	for _, case in ipairs({
		{ "adds", "- p|", "- [ ] p" },
		{ "adds to an empty item", "-|", "- [ ] " },
		{ "removes", "- [x] p|", "- p" },
		{ "adds before a cookie", "- [/] p|\n  - [x] a", "- [x] [1/1] p\n  - [x] a" },
		{ "removes and updates parents", "- [-] p [1/2]\n  - [x] a\n  - [ ] b|", "- [x] p [1/1]\n  - [x] a\n  - b" },
		{
			"adds below a heading",
			"# h|\n\n- a\n- [x] b\n- ```\n  c\n  ```",
			"# h\n\n- [ ] a\n- [x] b\n- ```\n  c\n  ```",
		},
	}) do
		local name, before, after = unpack(case)
		it("presence: " .. name, function()
			set_buffer(before)
			assert.is_true(lists.toggle_checkbox_presence())
			assert.are.equal(after, get_text())
		end)
	end

	it("can't add a checkbox before code or outside of lists", function()
		for _, before in ipairs({ "- ```|\n  a\n  ```", "- - a\n  - ```|\n    a\n    ```", "plain|" }) do
			set_buffer(before)
			assert.is_false(lists.toggle_checkbox_presence())
		end
	end)

	for _, case in ipairs({
		{
			"counts top level items of the section",
			"# H| [/] [%]\n\n- [x] a\n\ntext\n\n- [ ] c\n  - [x] d\n- [X] e\n\n```\n- [x] x\n```",
			"# H [2/3] [66%]\n\n- [x] a\n\ntext\n\n- [ ] c\n  - [x] d\n- [X] e\n\n```\n- [x] x\n```",
		},
		{
			"stays in its section",
			"# H| [/]\n\n- [x] a\n\n## Sub [/]\n\n- [ ] c",
			"# H [1/1]\n\n- [x] a\n\n## Sub [/]\n\n- [ ] c",
		},
		{ "setext heading", "H [/]\n===\n\n- [x] a|", "H [1/1]\n===\n\n- [x] a" },
		{ "paragraph", "Done| [9/9] and [%]\n\n- [x] a\n- [-] b", "Done [1/2] and [50%]\n\n- [x] a\n- [-] b" },
		{ "item without a box", "- p| [/]\n  - [x] a\n  - [ ] b", "- p [1/2]\n  - [x] a\n  - [ ] b" },
		{ "leading", "- [/] p|\n  - [x] a", "- [1/1] p\n  - [x] a" },
		{ "block quote", "> **[/]**|\n>\n> - [x] a\n\n- [ ] b", "> **[1/1]**\n>\n> - [x] a\n\n- [ ] b" },
		{ "nothing to count", "# H| [/] [%]", "# H [0/0] [0%]" },
		{ "doesn't fix parents", "- [ ] p| [/]\n  - [x] a", "- [ ] p [1/1]\n  - [x] a" },
	}) do
		local name, before, after = unpack(case)
		it("cookies: " .. name, function()
			set_buffer(before)
			assert.is_true(lists.update_statcookies())
			assert.are.equal(after, get_text())
		end)
	end

	it("leaves code and links alone", function()
		set_buffer("`[/]`| [1/2](url) [[1/2]] [x/y]\n\n- [x] a")
		assert.is_false(lists.update_statcookies())
		assert.are.equal("`[/]` [1/2](url) [[1/2]] [x/y]\n\n- [x] a", get_text())
	end)

	it("leaves links with a definition alone", function()
		set_buffer("See| [1/2], [3/4]: [5/6]\n\n- [x] a\n\n[1/2]: http://e.com\n\n> [ 5/6 ]: /u")
		lists.update_statcookies()
		assert.are.equal("See [1/2], [1/1]: [5/6]\n\n- [x] a\n\n[1/2]: http://e.com\n\n> [ 5/6 ]: /u", get_text())
	end)

	it("at_cursor needs the cursor on a cookie", function()
		set_buffer("|# H [/]")
		assert.is_false(lists.update_statcookies({ at_cursor = true }))
		vim.api.nvim_win_set_cursor(0, { 1, 5 })
		assert.is_true(lists.update_statcookies({ at_cursor = true }))
		assert.are.equal("# H [0/0]", get_text())
	end)

	it("updates on new items and level changes", function()
		set_buffer("# H [/]\n\n- [x] p [/]\n  - [x] a|")
		lists.insert_item("below")
		assert.are.equal("# H [0/1]\n\n- [-] p [1/2]\n  - [x] a\n  - [ ] ", get_text())
		assert.are.equal(5, vim.fn.line("."))
		vim.cmd.stopinsert()

		set_buffer("- [ ] p [/]\n- [x] a|")
		lists.change_level("indent")
		assert.are.equal("- [x] p [1/1]\n  - [x] a", get_text())
	end)

	it("undoes a toggle in one step", function()
		local before = "# H [0/1]\n\n- [ ] p [0/1]\n  - [ ] a"
		set_buffer("|" .. before)
		vim.o.undolevels = vim.o.undolevels -- closes the undo block
		vim.api.nvim_win_set_cursor(0, { 4, 8 })
		lists.toggle_checkbox()
		assert.are.equal("# H [1/1]\n\n- [x] p [1/1]\n  - [x] a", get_text())
		vim.cmd("silent undo")
		assert.are.equal(before, get_text())
	end)

	describe("setup", function()
		it("takes other characters", function()
			lists.setup({
				statcookies = { fraction = ":" },
				checkboxes = { checked = "✓", partial = { "/", "-" } },
			})
			set_buffer("- [-] p [:] [/]\n  - [✓] a\n  - [ ] b|\n  - [x] c")
			lists.toggle_checkbox()
			assert.are.equal("- [✓] p [2:2] [/]\n  - [✓] a\n  - [✓] b\n  - [x] c", get_text())
			vim.api.nvim_win_set_cursor(0, { 2, 0 })
			lists.toggle_checkbox()
			assert.are.equal("- [/] p [1:2] [/]\n  - [ ] a\n  - [✓] b\n  - [x] c", get_text())
		end)

		it("a checkbox wins over a leading cookie", function()
			lists.setup({ checkboxes = { partial = { "-", "/" } } })
			set_buffer("- [/] p|\n  - [x] a")
			assert.is_false(lists.update_statcookies())
		end)

		it("can skip leading cookies", function()
			lists.setup({ skip_leading_statcookies = true })
			set_buffer("- [/] p| [/]\n  - [x] a")
			lists.update_statcookies()
			assert.are.equal("- [/] p [1/1]\n  - [x] a", get_text())
		end)

		for _, opts in ipairs({
			{ checkboxes = { checked = {} } },
			{ checkboxes = { checked = "xx" } },
			{ checkboxes = { partial = "x" } },
			{ statcookies = { fraction = "%" } },
			{ statcookies = { fraction = "1" } },
			{ statcookies = { percent = "]" } },
			{ on_parent_toggle = "nope" },
		}) do
			it("rejects " .. vim.inspect(opts, { newline = "", indent = "" }), function()
				assert.is_false(pcall(lists.setup, opts))
				set_buffer("- [ ] a|") -- the previous options stay
				lists.toggle_checkbox()
				assert.are.equal("- [x] a", get_text())
			end)
		end
	end)
end)
