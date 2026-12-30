-- Lines turned into items, headings and code blocks. "@" marks the cursor, "$" the other end
-- of a linewise selection.
local lists = require("mdorg.list")
local subtree = require("mdorg.subtree")
local block = require("mdorg.block")

---@return string[] lines, any handled
local function run(action, input)
	vim.cmd("enew!")
	vim.bo.filetype = "markdown"
	local cursor, anchor
	local lines = {}
	for i, line in ipairs(vim.split(input, "\n")) do
		local at = line:find("@", 1, true)
		if at then
			cursor = { i, at - 1 }
		end
		anchor = line:find("$", 1, true) and i or anchor
		lines[i] = line:gsub("[@$]", "")
	end
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.api.nvim_win_set_cursor(0, anchor and { anchor, 0 } or cursor)
	if anchor then
		vim.cmd("normal! V")
		vim.api.nvim_win_set_cursor(0, cursor)
	end
	local handled = action()
	vim.cmd.stopinsert()
	return vim.api.nvim_buf_get_lines(0, 0, -1, false), handled
end

local function check(action, cases)
	for _, case in ipairs(cases) do
		it(case[1], function()
			local lines, handled = run(action, case[2])
			local expected = case[3] or (case[2]:gsub("[@$]", ""))
			assert.same(expected, table.concat(lines, "\n"))
			assert.same(case[3] ~= nil, handled)
			-- a refused action leaves the selection
			assert.is_true(not handled or vim.fn.mode() == "n")
			vim.cmd("normal! \27")
		end)
	end
end

describe("list.cycle_bullet", function()
	check(lists.cycle_bullet, {
		{ "changes the whole level only", "- @a\n  - kid\n- b", "+ a\n  - kid\n+ b" },
		{ "* to numbers, keeping the content aligned", "* @a\n  more\n  - kid\n* b", "1. a\n   more\n   - kid\n2. b" },
		{ "keeps the numbers", "3. @a\n4. b", "3) a\n4) b" },
		{ "numbers to bullets", "1) @a\n   - kid\n2) b", "- a\n  - kid\n- b" },
		{ "in a block quote", "> * @a\n> * b", "> 1. a\n> 2. b" },
		{ "keeping children indented with tabs", "1) @a\n\t- kid\n\t\t- grand", "- a\n   - kid\n\t   - grand" },
		{ "opts out of text", "te@xt" },
	})
end)

describe("list.change_level with tabs", function()
	check(function()
		return lists.change_level("indent")
	end, {
		{ "indents to the siblings", "- p\n\t- x\n- a@", "- p\n\t- x\n    - a" },
	})
	check(function()
		return lists.change_level("outdent")
	end, {
		{ "keeps the siblings below as children", "- p\n\t- a@\n\t- b", "- p\n- a\n  - b" },
	})
end)

describe("list.toggle_item", function()
	check(lists.toggle_item, {
		{ "a line", "a\nb@\nc", "a\n- b\nc" },
		{ "all lines, skipping items and blank ones", "$a\n\n- b\nc@", "- a\n\n- b\n- c" },
		{ "a quoted line", "> a@", "> - a" },
		{ "an item with a lazy continuation", "  - buy@ milk\nor tea", "  buy milk\nor tea" },
		{ "an item on the first line", "- [x] a@\n  more\n  - kid", "a\nmore\n- kid" },
		{ "a selection of nested items", "$- a\n  - b\n    - c@", "a\nb\nc" },
		{ "an item in the middle", "1. a\n2. b@\n3. c", "1. a\n\nb\n\n3. c" },
		{ "a nested item", "- a\n  - b@\n- c", "- a\n\n  b\n- c" },
		{ "a quoted item", "> - a\n> - b@", "> - a\n>\n> b" },
		{ "an item below text", "text\n- a@", "text\na" },
		{ "an empty item", "- @", "" },
		{ "an empty item right below text", "text\n* @", "text\n" },
		{ "an item above an empty one", "- a@\n- \n- c", "a\n\n- \n- c" },
		{ "an item above a thematic break", "- a@\n---", "a\n\n---" },
		{ "an item with children indented with tabs", "- a@\n\t- kid\n\t\t- grand", "a\n  - kid\n\t  - grand" },
		{ "items of two lists", "$- a\n\ntext\n\n1. b@\n2. c", "a\n\ntext\n\nb\n\n2. c" },
		{
			"a line above indented code",
			"text@\nmore\n\n    code\n      deep",
			"- text\nmore\n\n      code\n        deep",
		},
		{ "a heading above indented code", "$# A\n## B@\n\n    code", "- A\n  - B\n\n        code" },
		{ "a numbered heading", "## 1. A@", "- 1\\. A" },
		{
			"a heading with a half of a code block selected",
			"$# A\n\n```\nx@\n```\n\npara",
			"- A\n\n  ```\n  x\n  ```\n\npara",
		},
		{ "a heading", "## A@ ##\ntext", "- A\n\ntext" },
		{ "a setext heading", "A@\n===\n\ntext", "- A\n\ntext" },
		{
			"nested headings with their text",
			"$# A\n\ntext\n\n## B\n\n```\n  x\n```\n# C@",
			"- A\n\n  text\n\n  - B\n\n    ```\n      x\n    ```\n- C",
		},
		{ "not in code", "```\na@\n```" },
		{ "not a table", "| a@ | b |\n| - | - |" },
		{ "not a blank line", "a\n@\nb" },
	})

	it("updates parents, and cookies in all sections", function()
		local input = "# A [0/9]\n\n- [-] p [1/2]\n  - [x] a\n  - [ ] b@"
		local expected = { "# A [1/1]", "", "- [x] p [1/1]", "  - [x] a", "", "  b" }
		assert.same(expected, (run(lists.toggle_item, input)))
		input = "# A [0/1]\n\n$- [ ] a\n\n# B [0/2]\n\n- [ ] b@\n- [ ] c"
		expected = { "# A [0/0]", "", "a", "", "# B [0/1]", "", "b", "- [ ] c" }
		assert.same(expected, (run(lists.toggle_item, input)))
	end)

	it("updates cookies when an item with a checkbox goes", function()
		assert.same({ "# H [0/1]", "", "- [ ] a", "", "b" }, (run(lists.toggle_item, "# H [0/2]\n\n- [ ] a\n- [ ] b@")))
	end)
end)

describe("subtree.toggle_heading", function()
	check(subtree.toggle_heading, {
		{ "text without headings", "te@xt", "# text" },
		{ "text under a heading, as its child", "## A\n\nte@xt #\nmore", "## A\n\n### text \\#\nmore" },
		{ "at most level 6", "###### A\n\nb@", "###### A\n\n###### b" },
		{ "all lines", "$a\n\nb@", "# a\n\n# b" },
		{ "a heading to text", "x\n## A@ ##\n---\ny", "x\n\nA\n\n---\ny" },
		{ "a selection of headings", "$# A\ntext\n## B@", "A\n\ntext\n\nB" },
		{ "a setext heading", "A\nB@\n===\ntext", "A\nB\n\ntext" },
		{ "an item, leaving the rest a list", "- z\n- [ ] a@\n  more\n  - kid\n- c", "- z\n# a\nmore\n- kid\n- c" },
		{ "a deeply nested item", "- a\n  - b\n    - c@\n    - d\n- e", "- a\n  - b\n# c\n- d\n- e" },
		{ "a selection of nested items", "$1. a\n   - b\n2. c@\n3. d", "# a\n## b\n# c\n3. d" },
		{ "an item starting with a number", "- 5.5 cm@", "# 5.5 cm" },
		{ "an item, keeping the nesting below", "- a@\n  - k1\n- b\n  - k2", "# a\n- k1\n- b\n  - k2" },
		{ "an item with code in it", "- a@\n\n      code\n  - kid", "# a\n\n    code\n- kid" },
		{ "an item in a list indented with tabs", "- a@\n\t- k1\n\t\t- k2\n- b", "# a\n  - k1\n\t  - k2\n- b" },
		{ "lines below several headings", "$text\n\n## S\n\nmore@", "# text\n\n## S\n\n### more" },
		{ "a numbered heading to text", "## 1. Intro@", "1\\. Intro" },
		{ "a numbered heading back", "1\\. Intro@", "# 1. Intro" },
		{ "escaped markup stays", "\\*a\\*@", "# \\*a\\*" },
		{ "not in code", "```\na@\n```" },
		{ "not in a quote", "> a@" },
		{ "not a table", "| a@ | b |\n| - | - |" },
		{ "not a blank line", "@" },
	})
end)

it("subtree.toggle_heading keeps the cursor on the text", function()
	run(subtree.toggle_heading, "x\n## Abc@def\ny")
	assert.same({ 3, 3 }, vim.api.nvim_win_get_cursor(0))
	run(subtree.toggle_heading, "$# a\n# b\nAbcdef\n==@=")
	assert.same("Abcdef", vim.api.nvim_get_current_line())
end)

describe("block.wrap_in_code_block", function()
	check(block.wrap_in_code_block, {
		{ "a line", "a\nb@\nc", "a\n```\nb\n```\nc" },
		{ "a blank line", "a\n@", "a\n```\n\n```" },
		{ "with the indent of the lines", "- a\n\n$  x\n\n    y@", "- a\n\n  ```\n  x\n\n    y\n  ```" },
		{ "in a block quote", "$> a\n>\n> b@", "> ```\n> a\n>\n> b\n> ```" },
		{ "indented code", "a\n\n$    x\n      y@", "a\n\n```\nx\n  y\n```" },
		{ "a whole code block, with a longer fence", "$```lua\nx\n```@", "````\n```lua\nx\n```\n````" },
		{ "deeply indented code", "a\n\n            x@", "a\n\n```\n        x\n```" },
		{ "code in an item", "- a\n\n      x@", "- a\n\n  ```\n  x\n  ```" },
		{ "a deeply indented line of text", "a\n        b@", "a\n```\n        b\n```" },
		{ "not in a code block", "```\nx@\n```" },
		{ "not with a half of a code block", "$text\n```\ncode@\n```\nafter" },
	})
end)
