-- Cell, row and table textobjects, with evil-org's idea of around and inner.
local EditTable = require("mdorg.table.edit-table")
local TableParser = require("mdorg.table.parser")
local Model = require("mdorg.table.model")
local Region = require("mdorg.region")

local M = {}

---@alias TextobjectKind "cell" | "row" | "table"

---Regions of a row's cells. Around is what `d` has to remove for a valid row: the padding
---and the pipe on the right. Inner is the trimmed content, empty in a blank cell.
---@param line string
---@param lnum integer
---@param max_cells integer see `TableParser.split_row`
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
local function row_regions(line, lnum, max_cells, ai_type)
	local segs = TableParser.split_row(line, max_cells)
	local regions = {}
	local start = #segs[1] + 2 -- past the leading pipe
	for i = 2, #segs do
		local seg = segs[i]
		local has_pipe = i < #segs
		local content = vim.trim(seg)
		if not has_pipe and content == "" then
			break -- right of the trailing pipe
		end
		local first, last
		if ai_type == "a" then
			first, last = start, start + #seg - (has_pipe and 0 or 1)
		elseif content == "" then
			first = start + math.min(1, #seg)
		else
			first = start + #seg:match("^%s*")
			last = first + #content - 1
		end
		regions[#regions + 1] = {
			from = { line = lnum, col = first },
			to = last and { line = lnum, col = last },
			vis_mode = "v",
		}
		start = start + #seg + 1
	end
	return regions
end

---@return integer? first 1-based
---@return integer? last 1-based, inclusive
---@return string[]? lines
---@return TableModel? model
local function table_at_cursor()
	local first, last = EditTable.table_range_at(vim.fn.line("."))
	if not first or not last then
		return nil
	end
	local lines = vim.api.nvim_buf_get_lines(0, first - 1, last, false)
	local model = Model.parse(lines)
	if not model or not model.has_separator then
		return nil
	end
	return first, last, lines, model
end

---Cell under the cursor; nil outside a table and on the separator row
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region?
function M.cell(ai_type)
	local first, _, lines, model = table_at_cursor()
	if not first or not lines or not model then
		return nil
	end
	local lnum, byte_col = unpack(vim.api.nvim_win_get_cursor(0))
	local line_idx = lnum - first + 1
	local cur = Model.locate(model, lines, line_idx, byte_col)
	if cur.row == 0 then
		return nil
	end
	return row_regions(lines[line_idx], lnum, model.header_ncols, ai_type)[cur.col]
end

---Every cell of the table under the cursor but the cursor's own one
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
function M.other_cells(ai_type)
	local first, _, lines, model = table_at_cursor()
	if not first or not lines or not model then
		return {}
	end
	local current = M.cell(ai_type)
	local regions = {}
	for i, line in ipairs(lines) do
		if i ~= 2 then -- the separator
			for _, region in ipairs(row_regions(line, first + i - 1, model.header_ncols, ai_type)) do
				if not current or not vim.deep_equal(region.from, current.from) then
					regions[#regions + 1] = region
				end
			end
		end
	end
	return regions
end

---Line of the row under the cursor, the separator too. Inner is what org has as its contents:
---from the leading pipe on.
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region?
function M.row(ai_type)
	if not table_at_cursor() then
		return nil
	end
	local lnum = vim.fn.line(".")
	if ai_type == "a" then
		return Region.linewise(lnum, lnum)
	end
	local line = vim.fn.getline(lnum):gsub("%s+$", "")
	local pipe = #line:match("^%s*|")
	return pipe < #line
			and { from = { line = lnum, col = pipe + 1 }, to = { line = lnum, col = #line }, vis_mode = "v" }
		or nil
end

---Table under the cursor, linewise; around includes the blank lines below it, like `ap`
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region?
function M.table(ai_type)
	local first, last = table_at_cursor()
	if not first or not last then
		return nil
	end
	return Region.linewise(first, ai_type == "a" and Region.with_blank_below(last) or last)
end

return M
