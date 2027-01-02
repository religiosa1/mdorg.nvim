-- The org layer end to end: keys typed in a buffer with the preset mapped
local messages

local function open(lines, row, col, opts, filetype)
	require("mdorg").setup(vim.tbl_deep_extend("force", { keys = true }, opts or {}))
	vim.cmd("enew!")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.bo.filetype = filetype or "markdown"
	vim.api.nvim_win_set_cursor(0, { row, col })
end
local function get_buf()
	return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end
local function press(keys)
	vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

local tbl = { "| a   | b   |", "| --- | --- |", "| x   | y   |", "| z   | w   |" }

describe("key preset", function()
	local notify = vim.notify
	before_each(function()
		vim.g.maplocalleader = " m"
		messages = {}
		vim.notify = function(msg)
			table.insert(messages, msg)
		end
	end)
	after_each(function()
		vim.notify = notify
		vim.g.mdorg_table_auto_align = nil
		pcall(vim.keymap.del, "n", "<M-j>")
		vim.cmd("%bwipeout!")
	end)

	it("maps nothing by default", function()
		open(tbl, 3, 2, { keys = false })
		assert.same({}, vim.api.nvim_buf_get_keymap(0, "n"))
	end)

	it("<CR> changes a table cell, and is native elsewhere", function()
		open({ "text", "", unpack(tbl) }, 5, 2)
		press("<CR>new<Esc>")
		assert.same("| new    | y   |", get_buf()[5])
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		press("<CR>")
		assert.same(2, vim.fn.line("."))
	end)

	it("<CR> toggles a checkbox and updates a cookie, but follows a link", function()
		local opened
		local ui_open = vim.ui.open
		vim.ui.open = function(url)
			opened = url
		end
		open({ "# H [/]", "", "- [ ] a [l](https://e.com)", "- b" }, 3, 6)
		press("<CR>")
		assert.same({ "# H [1/1]", "", "- [x] a [l](https://e.com)", "- b" }, get_buf())
		vim.api.nvim_win_set_cursor(0, { 3, 9 })
		press("<CR>")
		vim.ui.open = ui_open
		assert.same("https://e.com", opened)
		assert.same("- [x] a [l](https://e.com)", get_buf()[3])

		vim.api.nvim_buf_set_lines(0, 0, 1, false, { "# H [/]" })
		vim.api.nvim_win_set_cursor(0, { 1, 5 })
		press("<CR>")
		assert.same("# H [1/1]", get_buf()[1])
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		press("<CR>")
		assert.same(2, vim.fn.line("."))
	end)

	it("checkbox keys work on the item, the selection and the section", function()
		open({ "# H [/]", "", "- a", "- b" }, 3, 0)
		press("Vj mX")
		assert.same({ "# H [0/2]", "", "- [ ] a", "- [ ] b" }, get_buf())
		press(" mx")
		assert.same({ "# H [1/2]", "", "- [ ] a", "- [x] b" }, get_buf())
		vim.api.nvim_buf_set_lines(0, 3, 4, false, {})
		press(" m#")
		assert.same({ "# H [0/1]", "", "- [ ] a" }, get_buf())
		vim.api.nvim_win_set_cursor(0, { 2, 0 })
		press(" mx")
		assert.same({ "Toggle checkbox: nothing to do here" }, messages)
	end)

	it("does without checkboxes when they're turned off", function()
		open({ "# H [/]", "", "- [ ] a", "- [ ] b" }, 3, 6, { list = { checkboxes = false } })
		for _, lhs in ipairs({ "x", "X", "#" }) do
			assert.same("", vim.fn.maparg(" m" .. lhs, "n"))
		end
		press("<CR>")
		assert.same(4, vim.fn.line("."))
		local lists = require("mdorg.list")
		assert.is_false(lists.toggle_checkbox())
		assert.is_false(lists.toggle_checkbox_presence())
		assert.is_false(lists.update_statcookies())
		press("<C-CR>c<Esc>")
		assert.same({ "# H [/]", "", "- [ ] a", "- [ ] b", "- [ ] c" }, get_buf())
		lists.setup()
	end)

	it("passes the list options on", function()
		open({ "- [ ] a" }, 1, 0, { list = { checkboxes = { checked = "X" } } })
		press("<CR>")
		assert.same("- [X] a", get_buf()[1])
		require("mdorg.list").setup()
	end)

	it("<CR> follows a link in a cell rather than blanking it", function()
		local opened
		local ui_open = vim.ui.open
		vim.ui.open = function(url)
			opened = url
		end
		open({ tbl[1], tbl[2], "| [l](https://e.com) | y |" }, 3, 3)
		press("<CR>")
		vim.ui.open = ui_open
		assert.same("https://e.com", opened)
		assert.same("| [l](https://e.com) | y |", get_buf()[3])
	end)

	it("insert <CR> goes to the next row, and splits the table past the last pipe", function()
		open(tbl, 3, 2)
		press("i<CR>N<Esc>")
		assert.same("| Nz   | w   |", get_buf()[4])
		open(tbl, 3, 2)
		press("A<CR>N<Esc>")
		assert.same({ "| x   | y   |", "N", "| z   | w   |" }, { unpack(get_buf(), 3) })
	end)

	it("<C-CR> inserts table rows or list items, with a count", function()
		open(tbl, 3, 2)
		press("2<C-CR><Esc>")
		assert.same(6, #get_buf())
		assert.same("| z   | w   |", get_buf()[6])
		open({ "1. a", "2. b" }, 1, 0)
		press("2<C-CR><Esc>")
		assert.same({ "1. a", "2. ", "3. ", "4. b" }, get_buf())
	end)

	it("O above a table's header opens a plain line", function()
		open(tbl, 1, 2)
		press("Otext<Esc>")
		assert.same({ "text", unpack(tbl) }, get_buf())
		open(tbl, 3, 2)
		press("On<Esc>")
		assert.same({ tbl[1], tbl[2], "| n    |     |", tbl[3], tbl[4] }, get_buf())
		open(tbl, 1, 2)
		press("on<Esc>")
		assert.same({ tbl[1], tbl[2], "| n    |     |", tbl[3], tbl[4] }, get_buf())
	end)

	it("<CR> jumps between a footnote and its definition", function()
		open({ "a[^1] b", "", "[^1]: note" }, 1, 2)
		press("<CR>")
		assert.same({ 3, 6 }, vim.api.nvim_win_get_cursor(0))
		press("<CR>")
		assert.same({ 1, 1 }, vim.api.nvim_win_get_cursor(0))
	end)

	it("adds a footnote, and goes back from it", function()
		open({ "word" }, 1, 3)
		vim.bo.undolevels = vim.bo.undolevels -- the setup is an undo step of its own
		press(" mfnote<Esc>")
		assert.same({ "word[^1]", "", "[^1]: note" }, get_buf())
		press(" mf")
		assert.same({ 1, 4 }, vim.api.nvim_win_get_cursor(0))
		vim.cmd("undo")
		assert.same({ "word" }, get_buf())
	end)

	it("]l and [l go between links", function()
		open({ "a [b](c)", "", "[[d]]" }, 1, 0)
		press("2]l")
		assert.same({ 3, 0 }, vim.api.nvim_win_get_cursor(0))
		press("[l")
		assert.same({ 1, 2 }, vim.api.nvim_win_get_cursor(0))
		press("gg0d]l")
		assert.same("[b](c)", get_buf()[1])
	end)

	it("toggles items and headings, on a selection too", function()
		open({ "a", "b" }, 1, 0)
		press(" m-")
		assert.same({ "- a", "b" }, get_buf())
		press(" m-")
		assert.same({ "+ a", "b" }, get_buf())
		press(" mi")
		assert.same({ "a", "b" }, get_buf())
		press("Vj m-")
		assert.same({ "- a", "- b" }, get_buf())
		assert.same("n", vim.fn.mode())
		press("ggVj m-")
		assert.same({ "a", "b" }, get_buf())
		press("gg mh")
		assert.same({ "# a", "b" }, get_buf())
		press(" m*")
		assert.same({ "a", "", "b" }, get_buf())
	end)

	it("an item turned into a heading loses its configured checkbox and isn't counted", function()
		local opts = { list = { checkboxes = { checked = "✓" } } }
		open({ "# H [2/3]", "", "- [✓] a", "- [✓] b [/]", "  - [ ] kid", "- [ ] c" }, 4, 0, opts)
		press(" mh")
		assert.same({ "# H [1/1]", "", "- [✓] a", "## b [0/2]", "- [ ] kid", "- [ ] c" }, get_buf())

		open({ "# H [0/3]", "", "- [ ] a", "- [ ] b", "- [ ] c" }, 4, 0)
		press("Vj m*")
		assert.same({ "# H [0/1]", "", "- [ ] a", "## b", "## c" }, get_buf())

		-- z is under the new heading, so it doesn't count for g either
		open({ "- [-] g", "  - [-] p", "    - [x] a", "    - [ ] b", "  - [ ] z" }, 4, 6)
		press(" mh")
		assert.same({ "- [x] g", "  - [x] p", "    - [x] a", "# b", "- [ ] z" }, get_buf())

		open({ "- [ ] a" }, 1, 0, { filetypes = { markdown = { "subtree" } } })
		press(" mh")
		assert.same({ "# a" }, get_buf())
		require("mdorg.list").setup()
	end)

	it("leaves counters alone when no checkbox goes", function()
		open({ "up by [50%]", "", "text", "", "- [ ] a" }, 3, 0)
		press(" mh")
		assert.same("up by [50%]", get_buf()[1])
	end)

	it("wraps lines in a code block, asking for the language", function()
		open({ "a", "b" }, 1, 0)
		press("Vj mClua<Esc>")
		assert.same({ "```lua", "a", "b", "```" }, get_buf())
		vim.api.nvim_win_set_cursor(0, { 2, 0 })
		press(" mC")
		assert.same({ "Wrap in a code block: nothing to do here" }, messages)
	end)

	it("<M-CR> inserts a list item, or a heading outside lists", function()
		open({ "- a" }, 1, 2)
		press("A<M-CR>b<Esc>")
		assert.same({ "- a", "- b" }, get_buf())
		open({ "## A", "text" }, 2, 0)
		press("<M-CR>B<Esc>")
		assert.same({ "## A", "text", "## B" }, get_buf())
	end)

	it("<M-CR> adds a heading in place, with another key for after the subtree", function()
		local after_subtree = { "subtree", "insert_heading", { respect_content = true } }
		local opts = {
			subtree = { insert_heading_respect_content = false },
			keys = { n = { ["<M-C-CR>"] = after_subtree }, i = { ["<M-C-CR>"] = after_subtree } },
		}
		open({ "# A", "text" }, 1, 2, opts)
		press("<M-CR>B<Esc>")
		assert.same({ "# A", "# B", "text" }, get_buf())
		open({ "# A", "text" }, 2, 0, opts)
		press("<M-CR>B <Esc>")
		assert.same({ "# A", "# B text" }, get_buf())
		open({ "# A", "text" }, 2, 0, opts)
		press("i<M-CR>B <Esc>")
		assert.same({ "# A", "# B text" }, get_buf())
		open({ "# A", "text" }, 1, 2, opts)
		press("<M-C-CR>B<Esc>")
		assert.same({ "# A", "text", "# B" }, get_buf())
		open({ "# A", "text" }, 1, 2, opts)
		press("A<M-C-CR>B<Esc>")
		assert.same({ "# A", "text", "# B" }, get_buf())
	end)

	it("<M-hjkl> act on headings, items, rows and columns", function()
		open({ "# A", "# B" }, 1, 0)
		press("<M-l>")
		assert.same({ "## A", "# B" }, get_buf())
		open({ "# A", "# B" }, 1, 0)
		press("<M-j>")
		assert.same({ "# B", "# A" }, get_buf())
		open({ "- a", "- b" }, 2, 2)
		press("<M-l>")
		assert.same({ "- a", "  - b" }, get_buf())
		open(tbl, 3, 2)
		press("<M-l>")
		assert.same("| y   | x   |", get_buf()[3])
		press("<M-j>")
		assert.same("| y   | x   |", get_buf()[4])
	end)

	it("falls back to a global mapping, also one made after attaching", function()
		local called = 0
		open({ "text" }, 1, 0)
		vim.keymap.set("n", "<M-j>", function()
			called = called + 1
		end)
		press("<M-j>")
		assert.same(1, called)
	end)

	it("a refused action doesn't fall back", function()
		local called = false
		vim.keymap.set("n", "<M-j>", function()
			called = true
		end)
		open({ "# A" }, 1, 0)
		press("<M-j>")
		assert.is_false(called)
		assert.same({ "Cannot move past superior level or buffer limit" }, messages)
	end)

	it("leaves tables' text alone with auto-align turned off", function()
		local ragged = { "| a | b |", "| - | - |", "| x | long |", "| z | w |" }
		open(ragged, 3, 2)
		vim.g.mdorg_table_auto_align = false
		press("<Tab>")
		assert.same({ 3, 6 }, vim.api.nvim_win_get_cursor(0))
		press("<CR>")
		assert.same(4, vim.fn.line("."))
		press("<M-l>")
		assert.same(ragged, get_buf())
	end)

	it("only moves in the tables of a read-only buffer", function()
		local ragged = { "| a | b |", "| - | - |", "| x | long |", "| z | w |" }
		open(ragged, 3, 2)
		vim.bo.modifiable = false
		press("<Tab>")
		assert.same({ 3, 6 }, vim.api.nvim_win_get_cursor(0))
		press("<CR>")
		assert.same(4, vim.fn.line("."))
		assert.same(ragged, get_buf())
	end)

	it("links and markup work in a filetype that has no parser of its own", function()
		open({ "a [text](#x) **bold**" }, 1, 3, { filetypes = { foo = true } }, "foo")
		assert.same("#x", require("mdorg.link").target_at_cursor())
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a [[note]] **bold**" })
		assert.same("note", require("mdorg.link").target_at_cursor())
		vim.api.nvim_win_set_cursor(0, { 1, 14 })
		press("cienew<Esc>")
		assert.same({ "a [[note]] **new**" }, get_buf())
	end)

	it("insert <CR> takes the selected completion, then goes to the next row", function()
		local completeopt = vim.o.completeopt
		vim.o.completeopt = "menuone,noinsert"
		open({ "foobar", "", "| a      |", "| ------ |", "| x      |", "| z      |" }, 5, 2)
		press("cwfoo<C-n><CR><Esc>")
		assert.is_true(vim.startswith(get_buf()[5], "| foobar "))
		assert.same(6, #get_buf())
		assert.same(5, vim.fn.line("."))
		-- already inserted: nothing is left to take
		vim.o.completeopt = "menuone"
		open({ "foobar", "", "| a      |", "| ------ |", "| x      |", "| z      |" }, 5, 2)
		press("cwfoo<C-n><CR><Esc>")
		assert.same(6, #get_buf())
		assert.same(6, vim.fn.line("."))
		vim.o.completeopt = completeopt
	end)

	it("maps leader keys, telling when they have nothing to act on", function()
		open({ "# A" }, 1, 0)
		press("<Space>msl")
		assert.same({ "## A" }, get_buf())
		press("<Space>mba")
		press("<Space>mbm")
		assert.same(2, #messages)
		assert.same({ "## A" }, get_buf())
	end)

	it("doesn't map what's turned off in the options", function()
		open({ "text" }, 1, 0, { link = { editing = false } })
		for _, lhs in ipairs({ " mls", " mll", " mlS", " mld", " mI" }) do
			assert.same({}, vim.fn.maparg(lhs, "n", false, true))
		end
		assert.same({}, vim.fn.maparg(" mll", "x", false, true))
		assert.is_not_nil(vim.fn.maparg(" mf", "n", false, true).callback)
	end)

	it("takes overrides, by mode", function()
		open({ "- a", "- b" }, 2, 2, {
			keys = {
				n = {
					["<M-l>"] = false,
					["<M-.>"] = "move_right",
					["<localleader>sl"] = false,
					["<localleader>x"] = function()
						vim.api.nvim_buf_set_lines(0, 0, 1, false, { "custom" })
					end,
				},
			},
		})
		press("<M-.>")
		assert.same({ "- a", "  - b" }, get_buf())
		press("<Space>mx")
		assert.same("custom", get_buf()[1])
		assert.same("", vim.fn.maparg("<M-l>", "n"))
		assert.same("", vim.fn.maparg(" msl", "n"))
		assert.is_true(vim.fn.maparg("<M-l>", "i") ~= "" or vim.fn.maparg("<M-l>", "i", false, true).callback ~= nil)
	end)

	it("an override by module falls back like any other", function()
		local fell_back = false
		vim.keymap.set("n", "<M-j>", function()
			fell_back = true
		end)
		open({ "text" }, 1, 0, { keys = { n = { ["<M-j>"] = { "list", "change_level", "indent" } } } })
		press("<M-j>")
		assert.is_true(fell_back)
		assert.same({}, messages)
	end)

	it("moves headings and items by a count, as far as they go", function()
		for _, prefix in ipairs({ "# ", "- " }) do
			local function lines(names)
				return vim.tbl_map(function(name)
					return prefix .. name
				end, vim.split(names, ""))
			end
			open(lines("abcd"), 1, 0)
			press("2<M-j>")
			assert.same(lines("bcad"), get_buf())
			press("9<M-k>")
			assert.same(lines("abcd"), get_buf())
			assert.same(1, #messages)
			messages = {}
		end
		open({ "# a", "# b", "# c" }, 1, 0)
		press("2 msj")
		assert.same({ "# b", "# c", "# a" }, get_buf())
	end)

	it("aligns on leaving insert mode where tables are enabled", function()
		local opts = {
			filetypes = { markdown = { "list" }, text = { "table" } },
			table = { align = { on_insert_leave = true } },
		}
		for filetype, expected in pairs({ markdown = "| xa | b |", text = "| xa  | b   |" }) do
			open({ "| a | b |", "| - | - |" }, 1, 2, opts, filetype)
			vim.api.nvim_feedkeys(vim.keycode("ix<Esc>"), "mx", false)
			assert.same(expected, get_buf()[1])
		end
	end)

	it("adds missing keys when the filetype changes", function()
		local opts = { filetypes = { markdown = true, text = { "table" } } }
		open({ "# a", "# b" }, 1, 0, opts, "text")
		assert.same("", vim.fn.maparg("gj", "n"))
		vim.bo.filetype = "markdown"
		press("gj")
		assert.same(2, vim.fn.line("."))
		press("<M-k>")
		assert.same({ "# b", "# a" }, get_buf())

		-- back and forth: nothing is mapped twice, mappings made since are kept
		vim.keymap.set("n", "gj", "gg", { buffer = 0 })
		vim.bo.filetype = "text"
		vim.bo.filetype = "markdown"
		assert.same("gg", vim.fn.maparg("gj", "n"))
	end)

	it("rejects unknown actions", function()
		local ok, err = pcall(require("mdorg").setup, { keys = { n = { ["<CR>"] = "dwimm" } } })
		assert.is_false(ok)
		assert.is_true(tostring(err):find("dwimm", 1, true) ~= nil)
	end)

	it("maps only what a filetype's modules can do", function()
		open(tbl, 3, 2, { filetypes = { text = { "table" } } }, "text")
		press("<CR>new<Esc>")
		assert.same("| new    | y   |", get_buf()[3])
		assert.same({}, vim.fn.maparg("<M-CR>", "n", false, true))
		assert.same({}, vim.fn.maparg(" msl", "n", false, true))
		assert.is_true(vim.fn.maparg(" mba", "n", false, true).callback ~= nil)
	end)

	it("<CR> expands an abbreviation, and changes nothing else", function()
		open({ "" }, 1, 0)
		vim.cmd("iabbrev <buffer> teh the")
		vim.bo.autoindent = true
		press("i  teh<CR><CR>x<Esc>")
		assert.same({ "  the", "", "  x" }, get_buf())
	end)

	it("a hjkl mode is one undo step, apart from the change before it", function()
		-- as a typed key would make
		local function break_undo()
			vim.o.undolevels = vim.o.undolevels
		end
		local Tables = require("mdorg.table")
		local move_row = Tables.move_row
		Tables.move_row = function(direction)
			move_row(direction)
			break_undo()
		end
		open(tbl, 3, 2)
		break_undo()
		press("x")
		break_undo()
		local before = get_buf()
		press(" mbmjk<Esc>")
		press(" mbmj<Esc>")
		Tables.move_row = move_row
		assert.same({ "| z   | w   |", "|     | y   |" }, { unpack(get_buf(), 3) })
		press("u")
		press("u")
		assert.same("|    | y   |", before[3])
		assert.same(before, get_buf())
	end)

	it("a hjkl mode hides render-markdown only where it's on", function()
		local loaded, enabled, calls = package.loaded["render-markdown"], true, {}
		package.loaded["render-markdown"] = {
			get = function()
				return enabled
			end,
			buf_disable = function()
				table.insert(calls, "disable")
			end,
			buf_enable = function()
				table.insert(calls, "enable")
			end,
		}
		open(tbl, 3, 2)
		press(" mbm<Esc>")
		enabled = false
		press(" mbm<Esc>")
		package.loaded["render-markdown"] = loaded
		assert.same({ "disable", "enable" }, calls)
	end)

	it("works after the buffer was deleted and opened again", function()
		local path = vim.fn.tempname() .. ".md"
		vim.fn.writefile({ "# A" }, path)
		require("mdorg").setup({ keys = true })
		for _ = 1, 2 do
			vim.cmd.edit(path)
			vim.bo.filetype = "markdown"
			press("<M-l>")
			assert.same({ "## A" }, get_buf())
			vim.cmd("bdelete!")
		end
	end)

	it("maps textobjects, cancelling the operator where there's none", function()
		open(tbl, 3, 6)
		press("cienew<Esc>")
		assert.same("| x   | new   |", get_buf()[3])
		press("dir")
		assert.same({ "" }, get_buf())
		open({ "# A", "text" }, 2, 0)
		press("cie")
		assert.same("n", vim.fn.mode())
		assert.same({ "# A", "text" }, get_buf())
		press("daR")
		assert.same({ "" }, get_buf())
	end)
end)

describe("textobj.mini_ai_spec", function()
	it("uses the fallback where there's no such object", function()
		open({ "text", "", unpack(tbl) }, 1, 0)
		local word = { "%f[%w]%w+" }
		local spec = require("mdorg.textobj").mini_ai_spec("e", word)
		assert.same(word, spec("i", "e", {}))
		vim.api.nvim_win_set_cursor(0, { 5, 2 })
		assert.same({ line = 5, col = 3 }, spec("i", "e", {}).from)
		vim.bo.filetype = "lua"
		assert.same(word, spec("i", "e", {}))
	end)
end)
