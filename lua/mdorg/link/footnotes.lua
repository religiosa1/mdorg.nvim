-- Footnotes: `[^label]` references and their `[^label]: text` definitions. Found by text, as the
-- parsers don't know them: a definition may be a paragraph or a link reference definition.
local M = {}

---@class mdorg.Footnote
---@field label string as compared: case doesn't matter
---@field row integer 0-based
---@field first integer 0-based column of the bracket
---@field last integer 0-based column past the closing one
---@field is_definition boolean

local BLOCKS_WITHOUT_MARKUP = {
	fenced_code_block = true,
	indented_code_block = true,
	html_block = true,
	minus_metadata = true,
	plus_metadata = true,
}

---@param node? TSNode
---@param types table<string, true>
---@return boolean
local function is_inside(node, types)
	while node and not types[node:type()] do
		node = node:parent()
	end
	return node ~= nil
end

---@param parser vim.treesitter.LanguageTree
---@param row integer 0-based
---@param col integer 0-based
---@return boolean
local function is_in_code(parser, row, col)
	parser:parse({ row, row + 1 })
	local position = { row, col, row, col }
	if is_inside(parser:named_node_for_range(position, { ignore_injections = true }), BLOCKS_WITHOUT_MARKUP) then
		return true
	end
	local inline = parser:children().markdown_inline
	return inline ~= nil and is_inside(inline:named_node_for_range(position), { code_span = true })
end

local FOOTNOTE = "()%[%^([^%[%]%s]+)%]()"

---@param parser vim.treesitter.LanguageTree
---@param first integer 0-based row
---@param last integer 0-based row, exclusive; -1 for the end of the buffer
---@param only_label? string default all of them
---@return mdorg.Footnote[]
local function find_footnotes(parser, first, last, only_label)
	local footnotes = {}
	for index, line in ipairs(vim.api.nvim_buf_get_lines(0, first, last, false)) do
		local row = first + index - 1
		for from, label, to in line:gmatch(FOOTNOTE) do
			label = vim.fn.tolower(label)
			-- the label first: looking for code is slow in long documents
			if (not only_label or label == only_label) and not is_in_code(parser, row, from - 1) then
				footnotes[#footnotes + 1] = {
					label = label,
					row = row,
					first = from - 1,
					last = to - 1,
					is_definition = line:sub(to, to) == ":" and line:sub(1, from - 1):match("^[%s>]*$") ~= nil,
				}
			end
		end
	end
	return footnotes
end

---The reference under the cursor, or the definition when it's on the first line of one
---@param parser vim.treesitter.LanguageTree
---@return mdorg.Footnote?
local function footnote_at_cursor(parser)
	local row, col = vim.fn.line(".") - 1, vim.fn.col(".") - 1
	local definition
	for _, footnote in ipairs(find_footnotes(parser, row, row + 1)) do
		if footnote.is_definition then
			definition = footnote
		elseif footnote.first <= col and col < footnote.last then
			return footnote
		end
	end
	return definition
end

---Definition of a reference, or the closest reference to a definition: above it, else below
---@param parser vim.treesitter.LanguageTree
---@param footnote mdorg.Footnote
---@return mdorg.Footnote?
local function counterpart(parser, footnote)
	local found
	for _, other in ipairs(find_footnotes(parser, 0, -1, footnote.label)) do
		if other.is_definition ~= footnote.is_definition then
			if not footnote.is_definition then
				return other
			end
			if found and other.row > footnote.row then
				break
			end
			found = other
		end
	end
	return found
end

---@param message string
local function warn(message)
	vim.notify(message, vim.log.levels.WARN, { title = "mdorg" })
end

---@return vim.treesitter.LanguageTree?
local function get_parser()
	return vim.treesitter.get_parser(0, "markdown", { error = false })
end

---@param parser vim.treesitter.LanguageTree
---@param footnote mdorg.Footnote
---@return boolean # false when there's nowhere to go
local function jump(parser, footnote)
	local target = counterpart(parser, footnote)
	if not target then
		return false
	end
	vim.cmd("normal! m'")
	-- in a definition, to its text
	local col = target.is_definition and target.last + #vim.fn.getline(target.row + 1):match("^:%s*", target.last + 1)
		or target.first
	vim.api.nvim_win_set_cursor(0, { target.row + 1, col })
	vim.cmd("normal! zv")
	return true
end

---Add an empty definition at the end of the buffer and start insert mode in it
---@param label string
local function add_definition(label)
	vim.cmd("normal! m'")
	local last = vim.fn.prevnonblank("$")
	local lines = { ("[^%s]: "):format(label) }
	if not vim.fn.getline(last):match("^%[%^[^%[%]%s]+%]:") then
		table.insert(lines, 1, "")
	end
	vim.api.nvim_buf_set_lines(0, last, last, false, lines)
	vim.api.nvim_win_set_cursor(0, { last + #lines, 0 })
	vim.cmd("normal! zv")
	vim.cmd.startinsert({ bang = true })
end

---@return string # the smallest number not in use, in code included
local function unused_label()
	local used = {}
	for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
		for _, label in line:gmatch(FOOTNOTE) do
			used[label] = true
		end
	end
	local number = 1
	while used[tostring(number)] do
		number = number + 1
	end
	return tostring(number)
end

---Go from a footnote reference to its definition, or from a definition to the reference
---@return boolean # false when the cursor is on neither
function M.follow()
	local parser = get_parser()
	local footnote = parser and footnote_at_cursor(parser)
	if not parser or not footnote then
		return false
	end
	if not jump(parser, footnote) then
		warn(("Footnote has no %s: %s"):format(footnote.is_definition and "reference" or "definition", footnote.label))
	end
	return true
end

---As org-footnote-action: jump between a reference and its definition, elsewhere add a new
---footnote after the cursor. A reference without a definition gets one.
---@return boolean # false without the markdown parser
function M.action()
	local parser = get_parser()
	if not parser then
		return false
	end
	local footnote = footnote_at_cursor(parser)
	if footnote and footnote.is_definition then
		return M.follow()
	end
	if footnote then
		if not jump(parser, footnote) then
			local line = vim.fn.getline(footnote.row + 1)
			add_definition(line:sub(footnote.first + 3, footnote.last - 1))
		end
		return true
	end
	if is_in_code(parser, vim.fn.line(".") - 1, vim.fn.col(".") - 1) then
		warn("Cannot insert a footnote in code")
		return true
	end
	local label = unused_label()
	vim.api.nvim_put({ ("[^%s]"):format(label) }, "c", true, false)
	add_definition(label)
	return true
end

return M
