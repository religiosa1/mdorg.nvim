local links = require("mdorg.link")

describe("links and IDs", function()
	local notify, input, select = vim.notify, vim.ui.input, vim.ui.select
	local dir, messages, prompts, answers, offered

	before_each(function()
		dir = vim.fs.normalize(vim.fn.resolve(vim.fn.tempname()))
		vim.fn.mkdir(dir .. "/sub", "p")
		messages, prompts, answers, offered = {}, {}, {}, nil
		vim.notify = function(msg)
			table.insert(messages, msg)
		end
		-- an answer is a text, true for the default, or false to cancel
		vim.ui.input = function(opts, on_confirm)
			table.insert(prompts, opts.prompt .. (opts.default or ""))
			local answer = table.remove(answers, 1)
			on_confirm(answer == true and (opts.default or "") or answer or nil)
		end
		-- an answer is an index
		vim.ui.select = function(items, opts, on_choice)
			offered = vim.tbl_map(opts.format_item, items)
			on_choice(items[table.remove(answers, 1)])
		end
	end)
	after_each(function()
		-- the list outlives buffers
		links.setup()
		vim.cmd("enew!")
		repeat
			messages = {}
			links.insert_last_link()
		until messages[1] == "No stored links"
		vim.notify, vim.ui.input, vim.ui.select = notify, input, select
		vim.cmd("%bwipeout!")
		vim.fn.delete(dir, "rf")
	end)

	local function open(name, lines, row, col)
		vim.cmd("edit! " .. vim.fn.fnameescape(dir .. "/" .. name))
		vim.bo.filetype = "markdown"
		vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
		vim.api.nvim_win_set_cursor(0, { row or 1, col or 0 })
		vim.bo.bufhidden = "hide"
	end
	local function get_buf()
		return vim.api.nvim_buf_get_lines(0, 0, -1, false)
	end
	---Store a link at the row, and return it as inserted into another file of the directory
	local function stored_link(lines, row, name)
		vim.o.hidden = true
		open(name or "a.md", lines, row)
		links.store_link()
		open("b.md", { "" })
		links.insert_last_link()
		return get_buf()[1]
	end

	describe("create_id", function()
		for _, case in ipairs({
			{ "block", { "one", "two  " }, 1, { "one", "two ^x" } },
			{ "block", { "- [ ] a", "  - b" }, 1, { "- [ ] a ^x", "  - b" } },
			{ "block", { "> - a", "> - b" }, 2, { "> - a", "> - b ^x" } },
			{ "html", { "one", "two" }, 2, { '<a id="x"></a>one', "two" } },
			{ "html", { "- [ ] a" }, 1, { '- [ ] <a id="x"></a>a' } },
			{ "html", { "- [-] a" }, 1, { '- [-] <a id="x"></a>a' } },
			{ "html", { "# A", "", "text" }, 1, { "# A", "", '<a id="x"></a>', "", "text" } },
			{ "html", { "# A", "text" }, 1, { "# A", "", '<a id="x"></a>', "", "text" } },
			{ "html", { "A", "===" }, 1, { "A", "===", "", '<a id="x"></a>' } },
			{ "html", { "> ## A", "> b" }, 1, { "> ## A", ">", '> <a id="x"></a>', ">", "> b" } },
			{ "html", { "- # A", "- b" }, 1, { "- # A", "", '  <a id="x"></a>', "", "- b" } },
			{ "html", { "a[^1]", "", "[^1]: b c" }, 3, { "a[^1]", "", '[^1]: <a id="x"></a>b c' } },
			{ "html", { "> [!NOTE]", "> a" }, 2, { "> [!NOTE]", '> <a id="x"></a>a' } },
			{
				"html",
				{ "# A", "", '<a id="b"></a>', "# B" },
				1,
				{ "# A", "", '<a id="x"></a>', "", '<a id="b"></a>', "# B" },
			},
			{ "attribute", { "## A" }, 1, { "## A {#x}" } },
			{ "attribute", { "## A {.b c=d}" }, 1, { "## A {#x .b c=d}" } },
			{ "attribute", { "## A {b}" }, 1, { "## A {b} {#x}" } },
			{ "attribute", { "A", "---" }, 2, { "A {#x}", "---" } },
		}) do
			local style, before, row, after = unpack(case)
			it(("writes %s in %q, and finds it"):format(style, table.concat(before, "\\n")), function()
				links.setup({ id_style = style })
				open("a.md", before, row)
				answers = { "x" }
				links.create_id()
				assert.same(after, get_buf())
				messages = {}
				links.create_id()
				assert.same(after, get_buf())
				assert.same({ "Already has an ID: x" }, messages)
			end)
		end

		it("changes nothing where the style can't be", function()
			for style, line in pairs({ block = "# A", attribute = "text" }) do
				links.setup({ id_style = style })
				open("a.md", { line })
				assert.is_true(links.create_id())
				assert.same({ line }, get_buf())
			end
			assert.same(2, #messages)
			assert.same({}, prompts)
		end)

		it("opts out where there's nothing to mark", function()
			for _, lines in ipairs({
				{ "" },
				{ "```", "code", "```" },
				{ "#" },
				{ "| a |", "| - |" },
				{ "", "> [!NOTE]" },
			}) do
				open("a.md", lines, #lines > 1 and 2 or 1)
				assert.is_false(links.create_id())
			end
		end)

		it("refuses a used or an invalid ID, and can be cancelled", function()
			open("a.md", { "a ^x", "", "b" }, 3)
			answers = { "x", "a-b", "", false }
			for _ = 1, 4 do
				links.create_id()
			end
			assert.same({ "a ^x", "", "b" }, get_buf())
			assert.same({ "ID is already in use: x", "An ID has only letters, digits and _: a-b" }, messages)
		end)

		it("suggests the heading's text, or something random", function()
			local lines = { "# Què's *new*?", "", '<a id="què-is"></a>', "", "# A", "", "# A", "", "text" }
			links.setup({ id_style = "html" })
			open("a.md", lines, 7)
			links.create_id()
			vim.api.nvim_win_set_cursor(0, { 9, 0 })
			links.create_id()
			links.setup({ id_style = "html", readable_ids = false })
			vim.api.nvim_win_set_cursor(0, { 7, 0 })
			links.create_id()
			assert.same("ID: a-1", prompts[1])
			assert.is_truthy(prompts[2]:match("^ID: %x%x%x%x%x%x$"))
			assert.is_truthy(prompts[3]:match("^ID: %x%x%x%x%x%x$"))
		end)
	end)

	describe("store_link", function()
		it("prefers the ID of the block, then of the heading, then its text", function()
			assert.same("[A](a.md#^p)", stored_link({ "# A", "", "text ^p" }, 3))
			assert.same("[A](a.md#h)", stored_link({ "# A {#h}", "", "text" }, 3))
			assert.same("[A](a.md#h)", stored_link({ "# A", '<a name="h"></a>', "", "text" }, 4))
			assert.same("[A b](a.md#a-b)", stored_link({ "# A b", "", "text" }, 3))
			assert.same("[A b](a.md#a-b)", stored_link({ "# A b ##", "", "> # C", "", "" }, 5))
			assert.same("[a](a.md)", stored_link({ "text" }, 1))
			assert.same("[A #](a.md#a-#)", stored_link({ "A #", "===" }, 1))
			assert.same("[A](a.md#y)", stored_link({ "## A ^x {#y} ##" }, 1))
			assert.same("[A](a.md#x)", stored_link({ "## A ## {#x}" }, 1))
		end)

		it("makes slugs of the configured style", function()
			local lines = { "# What's new: `v1.2` & [more](x.md)", "", "# É (b)", "", "# É b" }
			links.setup({ slug = "github" })
			assert.same("[What's new: `v1.2` & more](a.md#whats-new-v12--more)", stored_link(lines, 1))
			assert.same("[É b](a.md#é-b-1)", stored_link(lines, 5))
			local heading = "# _a b_ c_d __e__ `<T> _f_` [g][r] <b>h</b>"
			assert.same(
				"[_a b_ c_d __e__ `<T> _f_` g h](a.md#a-b-c_d-e-t-_f_-g-h)",
				stored_link({ heading, "", "[r]: x" }, 1)
			)
			links.setup()
			assert.same("[É (b)](a.md#é-%28b%29)", stored_link(lines, 3))
			links.setup({
				slug = function(heading)
					return heading:upper()
				end,
			})
			assert.same("[a](a.md#A)", stored_link({ "# a" }, 1))
		end)

		it("adds an ID only when configured", function()
			links.setup({ create_id = true })
			assert.is_truthy(stored_link({ "# A", "", "text" }, 3):match("^%[A%]%(a%.md#%^%x%x%x%x%x%x%)$"))
			assert.same("[A](a.md#a)", stored_link({ "# A" }, 1))
			links.setup({ create_id = true, id_style = "attribute" })
			assert.same("[A b](a.md#a-b)", stored_link({ "# A b", "", "text" }, 3))
			vim.cmd.buffer(vim.fn.bufnr(dir .. "/a.md"))
			assert.same({ "# A b {#a-b}", "", "text" }, get_buf())
		end)

		it("needs a file", function()
			vim.cmd("enew!")
			assert.is_true(links.store_link())
			assert.same({ "Can't link to a buffer without a file" }, messages)
		end)
	end)

	describe("insert_link", function()
		it("makes the path relative, and drops it in the same file", function()
			vim.o.hidden = true
			assert.same("[A](my%20%23%281%29.md#a)", stored_link({ "# A" }, 1, "my #(1).md"))
			open("a.md", { "# A", "", "é b" }, 1)
			links.store_link()
			vim.api.nvim_win_set_cursor(0, { 3, 0 })
			links.insert_last_link()
			assert.same("é[A](#a) b", get_buf()[3])
			assert.same({ 3, #"é[A](#a)" - 1 }, vim.api.nvim_win_get_cursor(0))
			vim.api.nvim_win_set_cursor(0, { 1, 0 })
			links.store_link()
			open("sub/c.md", { "" })
			links.insert_last_link()
			assert.same({ "[A](../a.md#a)" }, get_buf())
		end)

		it("offers the stored ones, newest first, and removes the inserted one", function()
			open("a.md", { "# A", "# B", "", "word" })
			for _, row in ipairs({ 1, 2, 1 }) do
				vim.api.nvim_win_set_cursor(0, { row, 0 })
				links.store_link()
			end
			vim.api.nvim_win_set_cursor(0, { 3, 0 })
			answers = { 2, "text" }
			links.insert_link()
			assert.same({ "A  #a", "B  #b", "Other..." }, offered)
			assert.same({ "Description: B" }, prompts)
			assert.same("[text](#b)", get_buf()[3])
			vim.api.nvim_win_set_cursor(0, { 4, 0 })
			vim.cmd("normal! ve")
			answers = { 1 }
			links.insert_link()
			assert.same("[word](#a)", get_buf()[4])
			links.insert_last_link()
			assert.same("No stored links", messages[#messages])
		end)

		it("keeps the stored ones when cancelled, or configured to", function()
			links.setup({ keep_stored = true })
			open("a.md", { "# A", "" })
			links.store_link()
			vim.api.nvim_win_set_cursor(0, { 2, 0 })
			links.insert_last_link()
			links.setup()
			answers = { 1, false }
			vim.api.nvim_buf_set_lines(0, 1, 2, false, { "" })
			links.insert_link()
			assert.same({ "# A", "" }, get_buf())
			links.insert_last_link()
			assert.same({ "# A", "[A](#a)" }, get_buf())
		end)

		for _, case in ipairs({
			{ "https://e.com", "", "<https://e.com>" },
			{ "https://e.com", "a [b] c", "[a [b] c](https://e.com)" },
			{ "x y.md", "a]", "[a\\]](<x y.md>)" },
			{ "x_(y).md", "", "[x_(y).md](x_(y).md)" },
			{ "<x y.md>", "a", "[a](<x y.md>)" },
			{ "<x> y.md", "a", "[a](<%3Cx%3E y.md>)" },
			{ "x.md", false, "" },
			{ "", nil, "" },
		}) do
			it(("takes a typed %q, %s"):format(case[1], vim.inspect(case[2])), function()
				open("a.md", { "" })
				answers = { case[1], case[2] }
				links.insert_link()
				assert.same({ case[3] }, get_buf())
			end)
		end

		it("leaves images, reference links and emails alone", function()
			for _, line in ipairs({ "a ![alt](i.png)", "a [text][ref]", "a [text][]", "a <me@e.com>" }) do
				open("a.md", { line, "", "[ref]: x", "[text]: x" }, 1, 5)
				assert.is_true(links.insert_link())
				assert.same(line, get_buf()[1])
			end
			assert.same(4, #messages)
			assert.same({}, prompts)
		end)

		it("doesn't put a link in a link", function()
			for _, keys in ipairs({ "0ve", "02fcve", "0v$", "0fbvh" }) do
				open("a.md", { "a [b c](x.md) d" })
				vim.cmd("normal! " .. keys)
				links.insert_link()
			end
			assert.same({ "a [b c](x.md) d" }, get_buf())
			assert.is_true(#messages >= 2)
		end)

		it("escapes pipes in tables", function()
			local table_lines = { "| [[c]] | [[c\\|b]] |", "| --- | --- |", "| x |  |" }
			open("a.md", table_lines, 1, 4)
			answers = { "to", "new" }
			links.insert_link()
			assert.same("| [[to\\|new]] | [[c\\|b]] |", get_buf()[1])
			vim.api.nvim_win_set_cursor(0, { 1, 18 })
			answers = { true, "d" }
			links.insert_link()
			assert.same("| [[to\\|new]] | [[c\\|d]] |", get_buf()[1])
			open("b.md", { "# a | b" })
			links.store_link()
			open("a.md", table_lines, 3, 2)
			links.insert_last_link()
			assert.same("| x[a \\| b](b.md#a-\\|-b) |  |", get_buf()[3])
		end)

		it("links the selection, if it's in one line", function()
			open("a.md", { "a été b", "c" }, 1, 2)
			vim.cmd("normal! ve")
			answers = { "x.md" }
			links.insert_link()
			assert.same({ "a [été](x.md) b", "c" }, get_buf())
			vim.cmd("normal! 0vj")
			links.insert_link()
			assert.same({ "a [été](x.md) b", "c" }, get_buf())
			assert.same(1, #messages)
			assert.same("n", vim.fn.mode())
		end)

		for _, case in ipairs({
			{ "a [b](c.md 'd') e", "Link: c.md", "Description: b", "a [new](to.md 'd') e" },
			{ "a [b]() e", "Link: ", "Description: b", "a [new](to.md) e" },
			{ "a <https://e.com> e", "Link: https://e.com", "Description: ", "a [new](to.md) e" },
			{ "a [[c#d|b]] e", "Link: c#d", "Description: b", "a [[to.md|new]] e" },
			{ "a [[c]] e", "Link: c", "Description: ", "a [[to.md|new]] e" },
			{ "a [b](<x y.md>) e", "Link: x y.md", "Description: b", "a [new](to.md) e" },
			{ "a [![i](p.png)](c.md) e", "Link: c.md", "Description: ![i](p.png)", "a [new](to.md) e" },
		}) do
			it(("changes %q"):format(case[1]), function()
				open("a.md", { case[1] }, 1, 4)
				answers = { "to.md", "new" }
				links.insert_link()
				assert.same({ case[2], case[3] }, prompts)
				assert.same({ case[4] }, get_buf())
			end)
		end

		it("leaves the buffer alone when it changed in the meantime", function()
			open("a.md", { "a" })
			vim.ui.input = function(_, on_confirm)
				vim.api.nvim_buf_set_lines(0, 0, 0, false, { "new" })
				on_confirm("x.md")
			end
			links.insert_link()
			assert.is_nil(table.concat(get_buf(), "\n"):match("x%.md"))
			-- and keeps the stored link
			links.store_link()
			answers = { 1 }
			links.insert_link()
			messages = {}
			links.insert_last_link()
			assert.same({}, messages)
		end)
	end)

	describe("remove_link", function()
		for _, case in ipairs({
			{ "é [b *c*](x.md 'd') e", "é b *c* e" },
			{ "é [](x.md) e", "é x.md e" },
			{ "[]()", "" },
			{ "é [[c#d|b]] e", "é b e" },
			{ "é [[c#d]] e", "é c#d e" },
			{ "é <https://e.com> e", "é https://e.com e" },
			{ "é [![i](p.png)](x.md) e", "é ![i](p.png) e" },
			{ "| [[c\\|b]] |", "| b |", "| - |" },
		}) do
			it(("leaves %q of %q"):format(case[2], case[1]), function()
				open("a.md", { case[1], case[3] }, 1, math.min(4, #case[1] - 1))
				assert.is_true(links.remove_link())
				assert.same({ case[2], case[3] }, get_buf())
				assert.same({ 1, #(case[1]:match("^[^%[<]*")) }, vim.api.nvim_win_get_cursor(0))
			end)
		end

		it("changes nothing without a link, or on other kinds", function()
			open("a.md", { "text ![a](b.png)" })
			assert.is_false(links.remove_link())
			vim.api.nvim_win_set_cursor(0, { 1, 7 })
			assert.is_true(links.remove_link())
			assert.same({ "text ![a](b.png)" }, get_buf())
			assert.same(1, #messages)
		end)
	end)

	it("do nothing with editing turned off", function()
		links.setup({ editing = false })
		open("a.md", { "# A" })
		for _, action in ipairs({ "store_link", "insert_link", "insert_last_link", "remove_link", "create_id" }) do
			assert.is_false(links[action]())
		end
		assert.same({}, messages)
	end)

	it("reject options that aren't there", function()
		assert.has_error(function()
			links.setup({ id_style = "wiki" })
		end, 'mdorg: link.id_style is one of block, html, attribute, got "wiki"')
		assert.has_error(function()
			links.setup({ slug = "gitlab" })
		end, 'mdorg: link.slug is one of oxide, github, got "gitlab"')
	end)
end)
