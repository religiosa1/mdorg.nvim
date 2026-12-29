-- Textobject regions: picking one out of nested ones and selecting it; the lines of the
-- selection; indents with tabs. Knows nothing about markdown; the one thing element modules share.
local M = {}

---@class mdorg.Position
---@field line integer 1-based
---@field col integer 1-based byte column

---mini.ai's region format
---@class mdorg.Region
---@field from mdorg.Position
---@field to? mdorg.Position inclusive; nil for an empty region, right before `from`
---@field vis_mode "v" | "V"

---@alias mdorg.TextobjectType "a" | "i"

---@param first integer 1-based
---@param last integer 1-based, inclusive
---@return mdorg.Region
function M.linewise(first, last)
	return {
		from = { line = first, col = 1 },
		to = { line = last, col = math.max(1, #vim.fn.getline(last)) },
		vis_mode = "V",
	}
end

---Empty when the end is before the start
---@param from_line integer 1-based
---@param from_col integer 1-based
---@param to_line integer
---@param to_col integer inclusive
---@return mdorg.Region
function M.charwise(from_line, from_col, to_line, to_col)
	local is_empty = to_line == from_line and to_col < from_col
	return {
		from = { line = from_line, col = from_col },
		to = not is_empty and { line = to_line, col = to_col } or nil,
		vis_mode = "v",
	}
end

---@param lnum integer
---@return boolean
function M.is_blank(lnum)
	return vim.fn.getline(lnum):match("^%s*$") ~= nil
end

---Last line of a block with the blank lines below it, like `ap`
---@param last integer
---@return integer
function M.with_blank_below(last)
	local line_count = vim.api.nvim_buf_line_count(0)
	while last < line_count and M.is_blank(last + 1) do
		last = last + 1
	end
	return last
end

---Last line of a block without its trailing blank lines
---@param first integer
---@param last integer
---@return integer
function M.without_blank_end(first, last)
	while last > first and M.is_blank(last) do
		last = last - 1
	end
	return last
end

---@param a mdorg.Position
---@param b mdorg.Position
---@return boolean
local function is_before(a, b)
	return a.line < b.line or (a.line == b.line and a.col < b.col)
end

---Order nested regions innermost first, dropping repeated ones
---@param regions mdorg.Region[]
---@return mdorg.Region[]
function M.sort_nested(regions)
	table.sort(regions, function(a, b)
		if a.from.line ~= b.from.line or a.from.col ~= b.from.col then
			return is_before(b.from, a.from)
		end
		return is_before(a.to or a.from, b.to or b.from)
	end)
	local unique = {}
	for _, region in ipairs(regions) do
		if not vim.deep_equal(region, unique[#unique]) then
			unique[#unique + 1] = region
		end
	end
	return unique
end

---@return "v"|"V"|"\22"|nil
function M.visual_mode()
	local mode = vim.fn.mode()
	return (mode == "v" or mode == "V" or mode == "\22") and mode or nil
end

-- whatever 'tabstop' is: markdown's
local TAB_WIDTH = 4

---Width of a text, tabs expanded
---@param text string without multibyte characters
---@param start? integer column it starts at, default 0
---@return integer
function M.columns(text, start)
	start = start or 0
	local column = start
	for char in text:gmatch(".") do
		column = column + (char == "\t" and TAB_WIDTH - column % TAB_WIDTH or 1)
	end
	return column - start
end

---@param indent string
---@param amount integer columns to add, negative to remove as many as there are
---@param start? integer column the indent starts at, default 0
---@return string
function M.shift_indent(indent, amount, start)
	start = start or 0
	local width = math.max(M.columns(indent, start) + amount, 0)
	if indent:find("\t") and start % TAB_WIDTH == 0 then
		return ("\t"):rep(math.floor(width / TAB_WIDTH)) .. (" "):rep(width % TAB_WIDTH)
	end
	return (" "):rep(width)
end

---Lines of the visual selection, or the cursor line without one
---@return integer first 1-based
---@return integer last 1-based, inclusive
function M.selected_lines()
	local cursor = vim.fn.line(".")
	local anchor = M.visual_mode() and vim.fn.line("v") or cursor
	return math.min(anchor, cursor), math.max(anchor, cursor)
end

---End the selection as an operator would
function M.end_visual()
	if M.visual_mode() then
		vim.cmd("normal! \27")
	end
end

---Current visual selection; nil if there's none, or it's one character: that's a fresh one,
---as for vim's own textobjects (`vap`)
---@return mdorg.Region?
local function selection()
	local mode = M.visual_mode()
	if not mode then
		return nil
	end
	local anchor, cursor = vim.fn.getpos("v"), vim.fn.getpos(".")
	if mode ~= "V" and anchor[2] == cursor[2] and anchor[3] == cursor[3] then
		return nil
	end
	local from, to = { line = anchor[2], col = anchor[3] }, { line = cursor[2], col = cursor[3] }
	if is_before(to, from) then
		from, to = to, from
	end
	if mode == "V" then
		from.col, to.col = 1, math.huge
	end
	return { from = from, to = to, vis_mode = mode }
end

---Region to select: the innermost one, `count - 1` levels out. Repeating it in visual mode
---goes further out each time; past the outermost region it stays there.
---@param regions mdorg.Region[] nested, innermost first
---@param count? integer default 1
---@return mdorg.Region?
function M.pick(regions, count)
	local index = count or 1
	local selected = selection()
	while selected and regions[index] do
		local region = regions[index]
		local is_covered = not is_before(region.from, selected.from)
			and not is_before(selected.to, region.to or region.from)
		if not is_covered then
			break
		end
		index = index + 1
	end
	return regions[index] or regions[#regions]
end

---Visually select a region, for `x` and `o` mappings
---@param region mdorg.Region
---@return boolean # false when it's empty and the operator can't act on nothing
local function select_region(region)
	local from, to = region.from, region.to
	if not to then
		if M.visual_mode() then
			to = from
		elseif vim.v.operator == "c" then
			-- give the operator a space to change
			vim.api.nvim_buf_set_text(0, from.line - 1, from.col - 1, from.line - 1, from.col - 1, { " " })
			to = from
		else
			return false
		end
	end
	M.end_visual()
	vim.api.nvim_win_set_cursor(0, { from.line, from.col - 1 })
	vim.cmd("normal! " .. region.vis_mode)
	vim.api.nvim_win_set_cursor(0, { to.line, to.col - 1 })
	return true
end

---Pick one of the regions by v:count1 and the current selection, and select it
---@param regions mdorg.Region[] nested, innermost first
---@return boolean # false when there's nothing to select
function M.select(regions)
	local region = M.pick(regions, vim.v.count1)
	return region ~= nil and select_region(region)
end

---Regions as a mini.ai spec. It gets one region, already picked: given a list, mini.ai
---would skip one that isn't under the cursor itself, like the text of a cell when on its padding.
---@param get_regions fun(ai_type: mdorg.TextobjectType): mdorg.Region[] nested, innermost first
---@param get_others? fun(ai_type: mdorg.TextobjectType): mdorg.Region[] for the next/last variants
---@return fun(ai_type: mdorg.TextobjectType, id: string, opts?: table): mdorg.Region|mdorg.Region[]
function M.mini_ai_spec(get_regions, get_others)
	return function(ai_type, _, opts)
		opts = opts or {}
		if opts.search_method == "next" or opts.search_method == "prev" then
			return get_others and get_others(ai_type) or {}
		end
		return M.pick(get_regions(ai_type), opts.n_times) or {}
	end
end

---@alias mdorg.GetRegions fun(kind: string, ai_type: mdorg.TextobjectType): mdorg.Region[]

---An element module's textobject functions, the same for all of them:
--- - `select_textobject(kind, ai_type)` for `x` and `o` mappings: selects the region under the
---   cursor; a count, or repeating it in visual mode, the ones around. False when there's none.
--- - `mini_ai_spec(kind)`: the same as a mini.ai spec.
---@param get_regions mdorg.GetRegions nested, innermost first
---@param get_others? mdorg.GetRegions for mini.ai's next/last variants
---@return fun(kind: string, ai_type: mdorg.TextobjectType): boolean select_textobject
---@return fun(kind: string): function mini_ai_spec
function M.textobject_functions(get_regions, get_others)
	return function(kind, ai_type)
		return M.select(get_regions(kind, ai_type))
	end, function(kind)
		return M.mini_ai_spec(function(ai_type)
			return get_regions(kind, ai_type)
		end, get_others and function(ai_type)
			return get_others(kind, ai_type)
		end)
	end
end

return M
