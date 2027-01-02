-- org-mode style subtree editing for markdown headings.
-- Every action works on the subtree whose heading owns the cursor line. When it can't act it
-- says why (with org's messages) and still returns true: false is only for "not on a heading"
-- where the action needs one, silently, so that its key can fall back.
local Ops = require("mdorg.subtree.ops")
local Region = require("mdorg.region")

local M = {}

local function notify(msg, level)
	vim.notify(msg, level or vim.log.levels.WARN, { title = "mdorg" })
end

---@param err? string
---@return boolean
local function report(err)
	if err then
		notify(err)
	end
	return true
end

---@param opts? MarkdownSubtreeConfig
function M.setup(opts)
	require("mdorg.subtree.config").setup(opts)
end

---Cursor is in a subtree: on or below a heading.
---@return boolean
function M.in_subtree()
	return Ops.current() ~= nil
end

---Cursor is on a heading line (any line of a setext heading).
---@return boolean
function M.is_heading()
	return require("mdorg.subtree.headings").is_heading_line(vim.fn.line("."))
end

---Promotes every heading of the subtree one level (org-promote-subtree).
---@return boolean
function M.promote()
	return report(Ops.shift(-1))
end

---Demotes every heading of the subtree one level (org-demote-subtree).
---@return boolean
function M.demote()
	return report(Ops.shift(1))
end

---Decrements the level of the heading under the cursor only, not of its children
---(org-do-promote).
---@return boolean # false when not on a heading line
function M.promote_heading()
	return M.is_heading() and report(Ops.shift(-1, true))
end

---Increments the level of the heading under the cursor only (org-do-demote).
---@return boolean # false when not on a heading line
function M.demote_heading()
	return M.is_heading() and report(Ops.shift(1, true))
end

---@param direction "up"|"down"
---@param count? integer
---@return string? err
local function move(direction, count)
	for _ = 1, count or vim.v.count1 do
		local err = Ops.move(direction)
		if err then
			return err
		end
	end
end

---Moves the subtree past its previous siblings (org-move-subtree-up).
---@param count? integer default v:count1; stops at the first sibling
---@return boolean
function M.move_up(count)
	return report(move("up", count))
end

---Moves the subtree past its next siblings (org-move-subtree-down).
---@param count? integer default v:count1; stops at the last sibling
---@return boolean
function M.move_down(count)
	return report(move("down", count))
end

---Goes to the next heading of the same level under the same parent, [count] times
---(org-forward-heading-same-level). Stays on the last one there is, like org.
---@param count? integer default v:count1
---@return boolean
function M.next_sibling(count)
	return report(Ops.goto_sibling("down", count or vim.v.count1))
end

---Goes to the previous heading of the same level under the same parent, [count] times
---(org-backward-heading-same-level). Stays on the first one there is, like org.
---@param count? integer default v:count1
---@return boolean
function M.prev_sibling(count)
	return report(Ops.goto_sibling("up", count or vim.v.count1))
end

---@class mdorg.InsertHeadingArgs
---@field respect_content? boolean after the subtree, instead of at the cursor; defaults to the
---`insert_heading_respect_content` option

---Adds a heading at the current subtree's level, and starts insert mode on it
---(org-insert-heading).
---@param args? mdorg.InsertHeadingArgs
---@return boolean
function M.insert_heading(args)
	local respect_content = args and args.respect_content
	if respect_content == nil then
		respect_content = require("mdorg.subtree.config").options.insert_heading_respect_content
	end
	local err = Ops.insert_heading(respect_content)
	if not err then
		-- a line turned into a heading is typed before, as in org
		local is_empty = vim.api.nvim_get_current_line():match("^#+ $") ~= nil
		vim.cmd.startinsert({ bang = is_empty })
	end
	return report(err)
end

---@class mdorg.ToggleHeadingArgs
---@field strip_checkbox? fun(text: string): string takes the checkbox off the text of an item;
---by default [ ], [x], [X] and [-]

---Turns a line of text or a list item into a heading, or a heading into text
---(org-toggle-heading). In visual mode does to all lines what the first one needs.
---@param opts? mdorg.ToggleHeadingArgs
---@return boolean # false when the line can't be a heading
function M.toggle_heading(opts)
	return require("mdorg.subtree.toggle").toggle(opts)
end

---@class DeleteArgs
---@field register? string register to delete into; defaults to v:register, "_" discards

---Deletes the subtree into a register (org-cut-subtree).
---@param args? DeleteArgs
---@return boolean
function M.delete(args)
	return report(Ops.delete((args or {}).register or vim.v.register))
end

---@class RefileArgs
---@field scope? "buffer"|"dir" targets from the current buffer only, or from every markdown
---file of the project (see `refile.root_markers`). Default "buffer"

---Picks a heading with vim.ui.select and moves the subtree under it as its last child, or to
---the top level of a file (org-refile).
---@param args? RefileArgs
---@return boolean
function M.refile(args)
	return report(require("mdorg.subtree.refile").refile((args or {}).scope or "buffer", notify))
end

---Subtrees around the cursor, innermost first: "a" the whole of them, "i" their bodies.
---@param _ "subtree" the only kind there is
---@param ai_type mdorg.TextobjectType
---@return mdorg.Region[]
function M.regions(_, ai_type)
	return vim.tbl_map(function(range)
		return Region.linewise(range.first, range.last)
	end, Ops.ranges(ai_type))
end

M.select_textobject, M.mini_ai_spec = Region.textobject_functions(M.regions)

return M
