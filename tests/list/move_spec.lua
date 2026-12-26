-- Expectations are org's (org-metadown/up in emacs -Q), unless markdown-specific
local lists = require("mdorg.list")

describe("list.move_item", function()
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

	--- "@" marks the cursor
	local function move(direction, lines, count)
		vim.cmd.enew()
		vim.bo.filetype = "markdown"
		local row, col
		for i, line in ipairs(lines) do
			local at = line:find("@", 1, true)
			if at then
				row, col = i, at - 1
				lines[i] = line:gsub("@", "")
			end
		end
		vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
		vim.api.nvim_win_set_cursor(0, { row, col })
		local handled = lists.move_item(direction, count)
		local result = vim.api.nvim_buf_get_lines(0, 0, -1, false)
		row, col = unpack(vim.api.nvim_win_get_cursor(0))
		result[row] = result[row]:sub(1, col) .. "@" .. result[row]:sub(col + 1)
		return result, handled
	end

	for _, case in ipairs({
		{
			"down with children, renumbering",
			"down",
			{ "1. o@ne", "   - kid", "2. two", "3. three" },
			{ "1. two", "2. o@ne", "   - kid", "3. three" },
		},
		{
			"up over an item with children",
			"up",
			{ "1. one", "   - kid", "2. t@wo", "3. three" },
			{ "1. t@wo", "2. one", "   - kid", "3. three" },
		},
		{
			"keeps blank lines in place",
			"down",
			{ "- @a", "", "- b", "", "", "x" },
			{ "- b", "", "- @a", "", "", "x" },
		},
		{ "with a count", "down", { "- @a", "- b", "- c", "- d" }, { "- b", "- c", "- @a", "- d" }, 2 },
		{ "stays in its own list", "down", { "- a", "  - @x", "  - y", "- b" }, { "- a", "  - y", "  - @x", "- b" } },
		{
			"realigns contents when the number gets wider",
			"down",
			{ "9. @a", "   - k", "10. b", "    - m" },
			{ "9. b", "   - m", "10. @a", "    - k" },
		},
		{ "from a continuation line", "down", { "- a", "  co@nt", "- b" }, { "- b", "- a", "  co@nt" } },
		{ "same numbers", "down", { "1. @a", "1. b" }, { "1. b", "1. @a" } },
		{ "in a quote", "down", { "> - @a", "> - b" }, { "> - b", "> - @a" } },
	}) do
		it(case[1], function()
			local lines, handled = move(case[2], case[3], case[5])
			assert.same(case[4], lines)
			assert.is_true(handled)
			assert.same({}, messages)
		end)
	end

	it("refuses past the ends of the list", function()
		assert.same({ "- a", "- @b" }, (move("down", { "- a", "- @b" })))
		assert.same({ "- @a", "- b" }, (move("up", { "- @a", "- b" })))
		assert.same({ "Cannot move this item further down", "Cannot move this item further up" }, messages)
	end)

	it("refuses an item on its parent's line", function()
		assert.same({ "- - @a", "  - b" }, (move("down", { "- - @a", "  - b" })))
		assert.same(1, #messages)
	end)

	it("returns false outside a list", function()
		local _, handled = move("down", { "te@xt" })
		assert.is_false(handled)
	end)
end)
