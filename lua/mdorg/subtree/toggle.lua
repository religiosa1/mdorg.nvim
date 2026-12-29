-- Turning text and list items into headings and back, as org-toggle-heading.
local Headings = require("mdorg.subtree.headings")
local Model = require("mdorg.subtree.model")
local Region = require("mdorg.region")

local M = {}

---@param heading Heading
---@return string[]
local function heading_text(heading)
	local lines = vim.api.nvim_buf_get_lines(0, heading.first - 1, heading.last, false)
	if heading.setext then
		return vim.list_slice(lines, 1, #lines - 1)
	end
	-- the leading space lets a bare closing sequence (`# #`) go too
	local text = (" " .. lines[1]:gsub("^%s*#+", "")):gsub("%s#+%s*$", "")
	return { Model.escape_start(vim.trim(text)) }
end

---@param headings Heading[]
---@param cursor_line integer
---@return integer cursor_line where its text is now
local function headings_to_text(headings, cursor_line)
	-- bottom-up, so the lines still to go stay valid
	for i = #headings, 1, -1 do
		local heading = headings[i]
		local lines = heading_text(heading)
		local last_text_line = heading.first + #lines - 1
		-- a paragraph of its own: it'd join the text around, or make a heading out of `---`
		if heading.last < vim.api.nvim_buf_line_count(0) and not Region.is_blank(heading.last + 1) then
			table.insert(lines, "")
		end
		local needs_blank_above = heading.first > 1 and not Region.is_blank(heading.first - 1)
		if needs_blank_above then
			table.insert(lines, 1, "")
		end
		if cursor_line > heading.last then
			cursor_line = cursor_line + #lines - (heading.last - heading.first + 1)
		elseif cursor_line >= heading.first then
			cursor_line = math.min(cursor_line, last_text_line) + (needs_blank_above and 1 or 0)
		end
		vim.api.nvim_buf_set_lines(0, heading.first - 1, heading.last, false, lines)
	end
	return cursor_line
end

---@class mdorg.HeadingSource line that can become a heading
---@field lnum integer 1-based
---@field kind "item"|"text"
---@field text string
---@field text_column integer display column of the text
---@field depth integer how many lists it's in
---@field list_end integer last line of the outermost of them, 0 outside lists

---@param root TSNode
---@param lnum integer 1-based
---@return mdorg.HeadingSource? nil for blank lines, headings, tables, code, and in block quotes
local function source_at(root, lnum)
	if Region.is_blank(lnum) then
		return nil
	end
	local line = vim.fn.getline(lnum):gsub("%s+$", "")
	local source = { lnum = lnum, kind = "text", text = vim.trim(line), depth = 0, list_end = 0 }
	local node = root:named_descendant_for_range(lnum - 1, #line - 1, lnum - 1, #line - 1)
	local has_text = false
	while node do
		local type = node:type()
		if type == "block_quote" or type:match("_heading$") then
			return nil
		elseif type == "paragraph" then
			has_text = true
		elseif type == "list_item" and node:start() == lnum - 1 then
			source.kind = "item"
			source.text = source.text:match("^[-*+]%s+(.*)$") or source.text:match("^%d+[.)]%s+(.*)$") or ""
		elseif type == "list" then
			local end_row, end_col = node:end_()
			source.depth = source.depth + 1
			source.list_end = end_col > 0 and end_row + 1 or end_row
		end
		node = node:parent()
	end
	if source.kind == "item" then
		has_text = has_text or source.text == ""
	end
	source.text_column = Region.columns(line:sub(1, #line - #source.text))
	return has_text and source or nil
end

---What followed the line in its list is under a heading now, where an indent makes it code
---@param lines string[] from the line 1 of the buffer
---@param first integer
---@param last integer
---@param width integer columns to remove; less from the first line on that doesn't have as many:
---there the item ends, and one around it goes on
local function dedent(lines, first, last, width)
	for i = first, last do
		local indent = lines[i]:match("^%s*")
		if indent ~= lines[i] then
			width = math.min(width, Region.columns(indent))
			lines[i] = Region.shift_indent(indent, -width) .. lines[i]:sub(#indent + 1)
		end
	end
end

---@param headings Heading[] all of the buffer
---@param first integer
---@param last integer
---@param strip_checkbox fun(text: string): string
---@return boolean # false when the first line can't be a heading
local function lines_to_headings(headings, first, last, strip_checkbox)
	local root = assert(vim.treesitter.get_parser(0, "markdown")):parse()[1]:root()
	local sources, min_depth = {}, math.huge
	for lnum = first, last do
		local source = source_at(root, lnum)
		if lnum == first and not source then
			return false
		end
		-- the first line decides what's converted
		if source and source.kind == (sources[1] or source).kind then
			sources[#sources + 1] = source
			min_depth = math.min(min_depth, source.depth)
		end
	end

	local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	local changed_last = last
	for i, source in ipairs(sources) do
		local next_source = sources[i + 1]
		-- a child of the heading it's under
		local parent = headings[Model.at(headings, source.lnum)]
		local level = parent and parent.level + 1 or 1
		local is_item = source.kind == "item"
		local nesting = is_item and source.depth - min_depth or 0
		local text = is_item and strip_checkbox(source.text) or source.text
		lines[source.lnum] = Model.atx_line(Model.unescape_start(text), math.min(level + nesting, 6))
		dedent(
			lines,
			source.lnum + 1,
			next_source and math.min(source.list_end, next_source.lnum - 1) or source.list_end,
			source.text_column
		)
		changed_last = math.max(changed_last, source.list_end)
	end
	vim.api.nvim_buf_set_lines(0, first - 1, changed_last, false, vim.list_slice(lines, first, changed_last))
	return true
end

---@param text string
---@return string
local function strip_common_checkbox(text)
	return (text:gsub("^%[[ xX-]%]%s+", ""))
end

---@param opts? mdorg.ToggleHeadingArgs
---@return boolean # false when there's nothing to turn into a heading
function M.toggle(opts)
	local headings = Headings.from_buffer(0)
	if not headings then
		return false
	end
	local first, last = Region.selected_lines()
	first = vim.fn.nextnonblank(first)
	if first == 0 or first > last then
		return false
	end

	local cursor_line = vim.fn.line(".")
	local from_end = #vim.fn.getline(".") - vim.fn.col(".") + 1
	local selected = vim.tbl_filter(function(heading)
		return heading.last >= first and heading.first <= last
	end, headings)
	if selected[1] and selected[1].first <= first then
		cursor_line = headings_to_text(selected, cursor_line)
	elseif not lines_to_headings(headings, first, last, opts and opts.strip_checkbox or strip_common_checkbox) then
		return false
	end
	Region.end_visual()
	-- keep the cursor on the same text
	vim.api.nvim_win_set_cursor(0, { cursor_line, math.max(#vim.fn.getline(cursor_line) - from_end, 0) })
	return true
end

return M
