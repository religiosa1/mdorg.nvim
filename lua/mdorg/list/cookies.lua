-- Org's statistics cookies: `[/]` and `[%]` in the text become `[1/3]` and `[33%]`, counting
-- the checkboxes of an item's children, or of the lists up to the next heading.
local Config = require("mdorg.list.config")
local Items = require("mdorg.list.items")

local M = {}

---What a cookie counts in: the item or the block quote it's in, nil for the section
---@param root TSNode
---@param row integer
---@param col integer
---@return TSNode?
local function container_at(root, row, col)
	return Items.closest(root:named_descendant_for_range(row, col, row, col), { "list_item", "block_quote" })
end

---Whether what's right after an item's marker isn't a cookie: it's a checkbox, or set to be skipped
---@param container? TSNode
---@param row integer
---@param col integer of the opening bracket
---@return boolean
local function is_taken_by_checkbox(container, row, col)
	if not container or container:type() ~= "list_item" then
		return false
	end
	local content_row, content_col = Items.content_position(container)
	if row ~= content_row or col ~= content_col then
		return false
	end
	return Items.parse_item(container).state ~= nil or Config.options.skip_leading_statcookies == true
end

---@param root TSNode
---@param first integer 0-based
---@param last integer 0-based, exclusive
---@return TSNode[] items of the top level lists in the section
local function section_items(root, first, last)
	local items = {}
	local query = vim.treesitter.query.parse("markdown", "(list) @list")
	for _, list in query:iter_captures(root, 0, first, last) do
		local is_top_level = not Items.closest(list:parent(), { "list_item", "block_quote" })
		local row = list:start()
		if is_top_level and row >= first and row < last then
			vim.list_extend(items, Items.children_of_type(list, "list_item"))
		end
	end
	return items
end

---@param items TSNode[]
---@param kind "fraction"|"percent"
---@return string
local function render(items, kind)
	local checked, total = 0, 0
	for _, item in ipairs(items) do
		local state = Items.parse_item(item).state
		total = total + (state and 1 or 0)
		checked = checked + (state == "checked" and 1 or 0)
	end
	local character = Config.options.statcookies[kind]
	if kind == "fraction" then
		return ("[%d%s%d]"):format(checked, character, total)
	end
	return ("[%d%s]"):format(math.floor(100 * checked / math.max(total, 1)), character)
end

---@class mdorg.Cookie
---@field row integer 0-based
---@field first integer 0-based column
---@field last integer 0-based column, exclusive
---@field kind "fraction"|"percent"
---@field container? TSNode
---@field section integer[] 0-based rows, end-exclusive

---Whether brackets in the text are only that: not code, nor a link
---@param parser vim.treesitter.LanguageTree
---@param line string
---@param row integer 0-based
---@param first integer 0-based column
---@param last integer 0-based column, exclusive
---@return boolean
local function is_plain_brackets(parser, line, row, first, last)
	-- [[1/2]] is a link to a note
	if line:sub(first, first) == "[" and line:sub(last + 1, last + 1) == "]" then
		return false
	end
	parser:parse({ row, row + 1 }) -- inline markup is in an injected tree
	-- NOTE: vim.treesitter.get_node goes by filetype, which may not be registered as markdown
	local node = parser:named_node_for_range({ row, first, row, first }, { ignore_injections = false })
	return node ~= nil and node:type() == "shortcut_link"
end

---Labels of `[label]: url` lines: the same brackets in the text are a link to that url
---@param root TSNode
---@return table<string, true>
local function defined_labels(root)
	local labels = {}
	for index, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
		for from, label in line:gmatch("()%[%s*([^%[%]]-)%s*%]:") do
			local row, col = index - 1, from - 1
			if Items.closest(root:named_descendant_for_range(row, col, row, col), { "link_reference_definition" }) then
				labels[label] = true
			end
		end
	end
	return labels
end

---@param parser vim.treesitter.LanguageTree
---@param root TSNode
---@param sections integer[][] 0-based rows, end-exclusive
---@return mdorg.Cookie[]
local function find_cookies(parser, root, sections)
	local characters = Config.options.statcookies
	local patterns = {
		fraction = "()%[%d*" .. vim.pesc(characters.fraction) .. "%d*%]()",
		percent = "()%[%d*" .. vim.pesc(characters.percent) .. "%]()",
	}
	local cookies = {}
	local labels
	-- text first: going through the inline trees is slow in long documents
	for _, section in ipairs(sections) do
		for index, line in ipairs(vim.api.nvim_buf_get_lines(0, section[1], section[2], false)) do
			local row = section[1] + index - 1
			for kind, pattern in pairs(patterns) do
				for from, to in line:gmatch(pattern) do
					local first, last = from - 1, to - 1
					local container = container_at(root, row, first)
					labels = labels or defined_labels(root)
					if
						not labels[line:sub(from + 1, last - 1)]
						and not is_taken_by_checkbox(container, row, first)
						and is_plain_brackets(parser, line, row, first, last)
					then
						cookies[#cookies + 1] = {
							row = row,
							first = first,
							last = last,
							kind = kind,
							container = container,
							section = section,
						}
					end
				end
			end
		end
	end
	return cookies
end

---@param parser vim.treesitter.LanguageTree
---@param root TSNode
---@param sections integer[][] 0-based rows, end-exclusive
---@return boolean # false when there are no cookies
local function update_sections(parser, root, sections)
	local cookies = find_cookies(parser, root, sections)
	-- from the end: a new width moves what's after it on the line
	table.sort(cookies, function(a, b)
		return a.row > b.row or (a.row == b.row and a.first > b.first)
	end)
	for _, cookie in ipairs(cookies) do
		local items = cookie.container and Items.children_of(cookie.container)
			or section_items(root, cookie.section[1], cookie.section[2])
		local text = render(items, cookie.kind)
		if text ~= Items.get_line(cookie.row):sub(cookie.first + 1, cookie.last) then
			vim.api.nvim_buf_set_text(0, cookie.row, cookie.first, cookie.row, cookie.last, { text })
		end
	end
	return #cookies > 0
end

---Recalculate the cookies in every section the items are in
---@param items TSNode[] in document order
function M.update_around(items)
	local parser = assert(vim.treesitter.get_parser(0, "markdown"))
	local root = parser:parse()[1]:root()
	local sections = {}
	for _, item in ipairs(items) do
		local row = item:start()
		local previous = sections[#sections]
		if not previous or row >= previous[2] then
			local first, last = Items.section_rows(root, row)
			sections[#sections + 1] = { first, last }
		end
	end
	update_sections(parser, root, sections)
end

---Recalculate the cookies in every section the lines are in
---@param first integer 1-based
---@param last integer
function M.update_lines(first, last)
	local parser = assert(vim.treesitter.get_parser(0, "markdown"))
	local root = parser:parse()[1]:root()
	last = math.min(last, vim.api.nvim_buf_line_count(0))
	local sections = {}
	local row = first - 1
	while row < last do
		local section_first, section_last = Items.section_rows(root, row)
		sections[#sections + 1] = { section_first, section_last }
		row = section_last
	end
	update_sections(parser, root, sections)
end

---Recalculate the cookies between the headings around the cursor (org-update-statistics-cookies)
---@param opts? { at_cursor?: boolean } at_cursor: only when the cursor is on one
---@return boolean # false when there are none
function M.update(opts)
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	if not parser then
		return false
	end
	local cursor = vim.api.nvim_win_get_cursor(0)
	local row, col = cursor[1] - 1, cursor[2]
	local root = parser:parse()[1]:root()
	if opts and opts.at_cursor then
		local is_on_cookie = vim.iter(find_cookies(parser, root, { { row, row + 1 } })):any(function(cookie)
			return cookie.first <= col and col < cookie.last
		end)
		if not is_on_cookie then
			return false
		end
	end

	local first, last = Items.section_rows(root, row)
	return update_sections(parser, root, { { first, last } })
end

return M
