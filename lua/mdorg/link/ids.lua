-- IDs of headings, paragraphs and list items: finding, suggesting and writing them
local Config = require("mdorg.link.config")
local Slug = require("mdorg.link.slug")

local M = {}

---@class mdorg.LinkBlock
---@field is_heading boolean
---@field first integer 0-based row
---@field last integer 0-based row, inclusive: the underline of a setext heading
---@field text_first integer 0-based row where the text starts
---@field text_col integer 0-based column where the text starts
---@field text_last integer 0-based last row of the text
---@field text string of a heading, without its ID; "" for others

---@param row integer 0-based
---@return string
local function get_line(row)
	return vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1] or ""
end

---Blank, or with nothing but block quote markers
---@param row integer 0-based
---@return boolean
local function is_blank(row)
	return get_line(row):match("^[%s>]*$") ~= nil
end

---@param text string
---@return string? id
local function html_id(text)
	local attributes = text:match("^<a(%s[^>]*)>")
	return attributes
		and (attributes:match("%sid%s*=%s*[\"']([^\"']+)[\"']") or attributes:match("%sname%s*=%s*[\"']([^\"']+)[\"']"))
end

---@param line string of an atx heading
---@return string
local function without_closing_hashes(line)
	-- the leading space lets them go when there's no text before them
	return ((" " .. line):gsub("%s#+%s*$", ""):gsub("^ ", ""))
end

-- each takes a line without its closing `##`, and returns the ID and the text before it
local at_line_end = {
	block = function(line)
		local before, id = (" " .. line):match("^(.-)%s+%^([%w_-]+)%s*$")
		return id, before
	end,
	attribute = function(line)
		local before, attributes = line:match("^(.-)%s*{([^{}]*)}%s*$")
		return attributes and (" " .. attributes):match("%s#([^%s#]+)"), before
	end,
}

---@param text string of a heading
---@return string
local function without_id(text)
	for _, style in ipairs({ "attribute", "block" }) do
		local id, before = at_line_end[style](text)
		text = id and before or text
	end
	return vim.trim((text:gsub("<a%s[^>]*>%s*</a>", "")))
end

---@param node TSNode heading or paragraph
---@return mdorg.LinkBlock? # nil without text
local function to_block(node)
	local is_heading = node:type() ~= "paragraph"
	local content = is_heading and node:field("heading_content")[1] or node
	if is_heading and content == node then
		return nil
	end
	local first, _, last, end_col = node:range()
	-- usually ends on the following line, at its start or past its indent and quote markers
	local ends_before = last > first and get_line(last):sub(1, end_col):match("^[%s>]*$")
	last = ends_before and last - 1 or last
	while last > first and is_blank(last) do
		last = last - 1
	end
	local block =
		{ is_heading = is_heading, first = first, last = last, text = "", text_first = first, text_last = last }
	local _, col = content:start()
	block.text_col = col + #get_line(first):sub(col + 1):match("^%s*")
	if is_heading then
		local text = vim.treesitter.get_node_text(content, 0):gsub("%s*\n[%s>]*", " ")
		if node:type() == "setext_heading" then
			block.text_last = last - 1
			block.text = without_id(text)
		else
			-- they may be on either side of the ID
			block.text = vim.trim(without_closing_hashes(without_id(without_closing_hashes(text))))
		end
		return block
	end
	-- these mean something only at the start of the line
	local text = get_line(first):sub(block.text_col + 1)
	if text:match("^%[!%a+%]") then -- callout, its text is below
		if last == first then
			return nil
		end
		block.text_first = first + 1
		block.text_col = #get_line(first + 1):match("^[%s>]*")
	else
		-- a footnote's label, or a box the parser doesn't know, as [-]
		block.text_col = block.text_col + #(text:match("^%[%^[^%[%]%s]+%]:%s*") or text:match("^%[[^%[%]]%]%s+") or "")
	end
	return block
end

---@return TSNode? root nil without the markdown parser
local function get_root()
	local parser = vim.treesitter.get_parser(0, "markdown", { error = false })
	return parser and parser:parse()[1]:root()
end

---@return mdorg.LinkBlock? heading or paragraph, of a list item too
function M.block_at_cursor()
	local root = get_root()
	local row = vim.fn.line(".") - 1
	-- end of the line: its start may still belong to a parent block
	local col = math.max(#get_line(row):gsub("%s+$", "") - 1, 0)
	local node = root and root:named_descendant_for_range(row, col, row, col)
	local found
	while node do
		local type = node:type()
		if type == "atx_heading" or type == "setext_heading" or (type == "paragraph" and not found) then
			found = node -- the text of a setext heading is a paragraph too
		end
		node = node:parent()
	end
	return found and to_block(found)
end

---@param node TSNode
---@return boolean # false for a heading in a list item or a block quote
local function is_structural(node)
	local parent = node:parent()
	while parent and parent:type() == "section" do
		parent = parent:parent()
	end
	return parent == nil or parent:type() == "document"
end

---@param last_row integer 0-based
---@return mdorg.LinkBlock[] headings starting up to the row
---@return mdorg.LinkBlock? closest one the row is under
local function headings_until(last_row)
	local root = get_root()
	local headings, closest = {}, nil
	if root then
		local query = vim.treesitter.query.parse("markdown", "[(atx_heading) (setext_heading)] @heading")
		for _, node in query:iter_captures(root, 0, 0, last_row + 1) do
			local heading = to_block(node)
			if heading then
				headings[#headings + 1] = heading
				closest = is_structural(node) and heading or closest
			end
		end
	end
	return headings, closest
end

---@return mdorg.LinkBlock? heading the cursor is under
function M.heading_above()
	local _, closest = headings_until(vim.fn.line(".") - 1)
	return closest
end

---@param heading mdorg.LinkBlock
---@return string[]
local function heading_texts(heading)
	return vim.tbl_map(function(other)
		return other.text
	end, (headings_until(heading.first)))
end

---@param heading mdorg.LinkBlock
---@return string
function M.slug(heading)
	return Slug.of(heading_texts(heading))
end

---@param block mdorg.LinkBlock
---@return string? id
---@return mdorg.IdStyle? style
function M.find(block)
	local last_line = get_line(block.text_last)
	local is_atx = block.is_heading and block.text_last == block.last
	last_line = is_atx and without_closing_hashes(last_line) or last_line
	local id = at_line_end.block(last_line)
	if id then
		return id, "block"
	end
	id = html_id(get_line(block.text_first):sub(block.text_col + 1))
	if not block.is_heading then
		return id, id and "html"
	end
	local below, line_count = block.last + 1, vim.api.nvim_buf_line_count(0)
	while below < line_count and is_blank(below) do
		below = below + 1
	end
	-- right above another heading it's of that one
	local is_next_heading = below > block.last + 1 and get_line(below + 1):match("^[%s>]*#+%s")
	local anchor = not is_next_heading and get_line(below):match("^[%s>]*(<a%s[^>]*>%s*</a>)%s*$")
	id = id or (anchor and html_id(anchor))
	if id then
		return id, "html"
	end
	id = at_line_end.attribute(last_line)
	return id, id and "attribute"
end

---@param id string
---@param style mdorg.IdStyle
---@return string # what a link to it has after the file
function M.fragment(id, style)
	return (style == "block" and "#^" or "#") .. id
end

---@param block mdorg.LinkBlock
---@return boolean # whether an ID of the configured style can be there
function M.can_mark(block)
	local style = Config.options.id_style
	return style == "html" or (style == "attribute") == block.is_heading
end

---@param id string
---@return boolean
local function is_used(id)
	for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
		-- matching every line for each ID to try is slow in long documents
		if line:find(id, 1, true) then
			local text = without_closing_hashes(line)
			if at_line_end.block(text) == id or at_line_end.attribute(text) == id then
				return true
			end
			for start in line:gmatch("()<a%s") do
				if html_id(line:sub(start)) == id then
					return true
				end
			end
		end
	end
	return false
end

---@param block mdorg.LinkBlock
---@return string id not in use
function M.suggest(block)
	local base = block.is_heading and Config.options.readable_ids and Slug.github(heading_texts(block)) or ""
	local id, number = base, 0
	while id == "" or is_used(id) do
		number = number + 1
		id = base ~= "" and base .. "-" .. number or vim.text.hexencode(assert(vim.uv.random(3))):lower()
	end
	return id
end

---@param id string
---@return string? problem
function M.problem_with(id)
	if Config.options.id_style == "block" then
		-- markdown-oxide reads nothing else
		if not id:match("^[%w_]+$") then
			return "An ID has only letters, digits and _: " .. id
		end
	elseif not id:match("^[^%s\"'<>{}()%[%]#%%\\]+$") then
		return "An ID can't have spaces, quotes, brackets, #, % or \\: " .. id
	end
	return is_used(id) and "ID is already in use: " .. id or nil
end

---@param heading mdorg.LinkBlock
---@param anchor string
local function add_below(heading, anchor)
	-- `- > ## heading` goes on with `  > `
	local prefix = get_line(heading.first):sub(1, heading.text_col):gsub("#+%s*$", ""):gsub("[^%s>]", " ")
	local blank = prefix:gsub("%s+$", "")
	local below = heading.last + 1
	local lines = { blank, prefix .. anchor }
	if below < vim.api.nvim_buf_line_count(0) and not is_blank(below) then
		lines[3] = blank
	end
	vim.api.nvim_buf_set_lines(0, below, below, false, lines)
end

---Write an ID in the configured style
---@param block mdorg.LinkBlock one that `can_mark`
---@param id string
function M.add(block, id)
	local style = Config.options.id_style
	if style == "html" then
		local anchor = ('<a id="%s"></a>'):format(id)
		if block.is_heading then
			add_below(block, anchor)
		else
			vim.api.nvim_buf_set_text(0, block.text_first, block.text_col, block.text_first, block.text_col, { anchor })
		end
		return
	end
	local line = get_line(block.text_last)
	local text = line:gsub("%s+$", "")
	-- only the last {} are read: add to `{.class}` or `{key=value}`
	local attributes = style == "attribute" and (text:match("(){%s*%.[^{}]*}$") or text:match("(){%s*[%w-]+=[^{}]*}$"))
	if attributes then
		vim.api.nvim_buf_set_text(0, block.text_last, attributes, block.text_last, attributes, { "#" .. id .. " " })
		return
	end
	local mark = style == "block" and " ^" .. id or (" {#%s}"):format(id)
	vim.api.nvim_buf_set_text(0, block.text_last, #text, block.text_last, #line, { mark })
end

return M
