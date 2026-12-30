-- Storing links to a place and inserting them elsewhere, as org-store-link and org-insert-link
local AtCursor = require("mdorg.link.at-cursor")
local Config = require("mdorg.link.config")
local Ids = require("mdorg.link.ids")
local Region = require("mdorg.region")
local Slug = require("mdorg.link.slug")

local M = {}

---@class mdorg.StoredLink
---@field path string absolute
---@field fragment string "" for the file itself, otherwise starts with #
---@field text string

local CANT_CHANGE = "Can't change an image, a reference link or an email"

---@type mdorg.StoredLink[] newest first
local stored = {}

---@param message string
---@param level? integer default WARN
local function notify(message, level)
	vim.notify(message, level or vim.log.levels.WARN, { title = "mdorg" })
end

---Percent-encode what would end the link
---@param text string
---@param extra? string more characters to encode
---@return string
local function encode(text, extra)
	return (
		text:gsub("[%s%%()<>%[%]\\" .. (extra or "") .. "]", function(char)
			return ("%%%02X"):format(char:byte())
		end)
	)
end

---Link text: brackets without a pair would end it
---@param text string
---@return string
local function escape_text(text)
	local unpaired = text:gsub("\\.", ""):gsub("%b[]", ""):match("[%[%]]")
	return unpaired and (text:gsub("\\?([%[%]])", "\\%1")) or text
end

---@param target string
---@param text string
---@param title? string
---@return string
local function format_link(target, text, title)
	if text == "" and AtCursor.is_url(target) and not title and not target:match("[%s<>]") then
		return ("<%s>"):format(target)
	end
	local destination = target
	if target:match("%s") or target:match("^<") or target:gsub("%b()", ""):match("[()]") then
		destination = ("<%s>"):format(target:gsub("[<>]", { ["<"] = "%3C", [">"] = "%3E" }))
	end
	text = escape_text(text ~= "" and text or target)
	return ("[%s](%s%s)"):format(text, destination, title and " " .. title or "")
end

---@return string? path of the current buffer, nil when it isn't a file
local function buffer_path()
	local name = vim.api.nvim_buf_get_name(0)
	return name ~= "" and vim.bo.buftype == "" and vim.fs.normalize(vim.fn.fnamemodify(name, ":p")) or nil
end

---@param path string
---@param from string directory
---@return string # absolute when there's no way to it, as from another drive
local function relative_path(path, from)
	local up = ""
	while true do
		local relative = vim.fs.relpath(from, path)
		if relative then
			return up .. relative
		end
		local parent = vim.fs.dirname(from)
		if parent == from then
			return path
		end
		from, up = parent, up .. "../"
	end
end

---@param link mdorg.StoredLink
---@return string # target of a link in the current buffer
local function target_from_here(link)
	local here = buffer_path()
	if here == link.path and link.fragment ~= "" then
		return link.fragment
	end
	local path = relative_path(link.path, here and vim.fs.dirname(here) or vim.fs.normalize(vim.fn.getcwd()))
	-- # would start the fragment, `a:` be a scheme
	return encode(path, "#?:") .. link.fragment
end

---Fragment of a link to the cursor position. May add an ID, if configured.
---@param block? mdorg.LinkBlock at the cursor
---@param heading? mdorg.LinkBlock the block itself, or the one it's under
---@return string
local function fragment_at_cursor(block, heading)
	for _, candidate in pairs({ block, heading }) do
		local id, style = Ids.find(candidate)
		if not id and Config.options.create_id and vim.bo.modifiable and Ids.can_mark(candidate) then
			id, style = Ids.suggest(candidate), Config.options.id_style
			Ids.add(candidate, id)
		end
		if id then
			return Ids.fragment(id, style)
		end
	end
	return heading and "#" .. encode(Ids.slug(heading)) or ""
end

---@param link mdorg.StoredLink
local function remove_stored(link)
	stored = vim.tbl_filter(function(other)
		return not vim.deep_equal(other, link)
	end, stored)
end

---Store a link to the paragraph, list item or heading under the cursor: by its ID, else by the
---one of the heading above, or that heading's text (org-store-link)
---@return boolean
function M.store_link()
	local path = buffer_path()
	if not path then
		notify("Can't link to a buffer without a file")
		return true
	end
	local block = Ids.block_at_cursor()
	local heading = block and block.is_heading and block or Ids.heading_above()
	local text = heading and Slug.plain_text(heading.text) or vim.fn.fnamemodify(path, ":t:r")
	local link = { path = path, fragment = fragment_at_cursor(block, heading), text = text }
	remove_stored(link)
	table.insert(stored, 1, link)
	notify(("Stored a link to %s%s"):format(vim.fs.basename(path), link.fragment), vim.log.levels.INFO)
	return true
end

---Prompts may be windows of their own, and leave time to change the buffer
---@param action fun(...) for the current buffer, whatever is current when it's called
---@return fun(...): boolean # warns and returns false instead if the buffer has changed by then
local function if_unchanged(action)
	local buf, tick = vim.api.nvim_get_current_buf(), vim.api.nvim_buf_get_changedtick(0)
	return function(...)
		if not vim.api.nvim_buf_is_valid(buf) or vim.api.nvim_buf_get_changedtick(buf) ~= tick then
			notify("The buffer has changed, nothing added")
			return false
		end
		local args = { ... }
		vim.api.nvim_buf_call(buf, function()
			action(unpack(args))
		end)
		return true
	end
end

---@param range integer[] 0-based, end exclusive
---@return fun(link: string): boolean # replaces the range in the current buffer
local function replacer(range)
	local win = vim.api.nvim_get_current_win()
	local is_in_table = AtCursor.is_in_table(range[1])
	return if_unchanged(function(text)
		if is_in_table then
			text = text:gsub("\\?|", "\\|")
		end
		local buf = vim.api.nvim_get_current_buf()
		vim.api.nvim_buf_set_text(buf, range[1], range[2], range[3], range[4], { text })
		if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
			vim.api.nvim_win_set_cursor(win, { range[1] + 1, math.max(range[2] + #text - 1, 0) })
		end
	end)
end

---@param prompt string
---@param default? string
---@param on_text fun(text: string) not called when cancelled
local function ask(prompt, default, on_text)
	vim.ui.input({ prompt = prompt, default = default }, function(text)
		if text then
			on_text(vim.trim(text))
		end
	end)
end

---@param default? string
---@param on_target fun(target: string)
local function ask_target(default, on_target)
	ask("Link: ", default, function(target)
		target = target:gsub("^<(.*)>$", "%1")
		if target ~= "" then
			on_target(target)
		end
	end)
end

---@param link mdorg.Link
local function edit(link)
	local replace = replacer(link.range)
	ask_target(link.target, function(target)
		ask("Description: ", link.text, function(text)
			if not link.is_wiki then
				replace(format_link(target, text, link.title))
			elseif text == "" then
				replace(("[[%s]]"):format(target))
			else
				replace(("[[%s|%s]]"):format(target, text))
			end
		end)
	end)
end

---@return integer[] empty range after the cursor
local function after_cursor()
	local row, col = vim.fn.line(".") - 1, vim.fn.col(".") - 1
	col = col + #vim.fn.matchstr(vim.fn.getline("."), ".", col)
	return { row, col, row, col }
end

---@return string? text nil when there's more than a part of one line
---@return integer[] range
local function selected_text()
	local from, to = vim.fn.getpos("v"), vim.fn.getpos(".")
	if Region.visual_mode() ~= "v" or from[2] ~= to[2] then
		return nil, {}
	end
	local text = vim.fn.getregion(from, to)[1]
	local row, col = from[2] - 1, math.min(from[3], to[3]) - 1
	return text, { row, col, row, col + #text }
end

---@param range integer[] 0-based, in one row, end exclusive
---@return boolean
local function has_link(range)
	return vim.iter(AtCursor.link_ranges(range[1], range[1] + 1)):any(function(link)
		local starts_before = link[1] < range[1] or link[2] < range[4]
		local ends_after = link[3] > range[1] or link[4] > range[2]
		return starts_before and ends_after
	end)
end

---@param link mdorg.StoredLink
local function forget(link)
	if not Config.options.keep_stored then
		remove_stored(link)
	end
end

---Insert a link after the cursor, or make one of the selected text: one of the stored, or typed
---in. Changes the link under the cursor, if any. (org-insert-link)
---@return boolean
function M.insert_link()
	local selection, range
	if Region.visual_mode() then
		selection, range = selected_text()
		Region.end_visual()
		if not selection then
			notify("Select a part of one line to make it a link")
			return true
		end
		if has_link(range) then
			notify("There's already a link in the selection")
			return true
		end
	else
		local link = AtCursor.get()
		if link and link.is_other then
			notify(CANT_CHANGE)
			return true
		elseif link then
			edit(link)
			return true
		end
		range = after_cursor()
	end

	local replace = replacer(range)
	---@param target string
	---@param link? mdorg.StoredLink the target is of
	local function insert(target, link)
		local function finish(text)
			if replace(format_link(target, text)) and link then
				forget(link)
			end
		end
		if selection then
			finish(selection)
		else
			ask("Description: ", link and link.text, finish)
		end
	end
	if #stored == 0 then
		ask_target(nil, insert)
		return true
	end

	local choices = vim.tbl_map(function(link)
		return { link = link, target = target_from_here(link) }
	end, stored)
	choices[#choices + 1] = {}
	vim.ui.select(choices, {
		prompt = "Insert link",
		format_item = function(choice)
			return choice.link and ("%s  %s"):format(choice.link.text, choice.target) or "Other..."
		end,
	}, function(choice)
		if choice and choice.link then
			insert(choice.target, choice.link)
		elseif choice then
			ask_target(nil, insert)
		end
	end)
	return true
end

---Insert the link stored last after the cursor (org-insert-last-stored-link)
---@return boolean
function M.insert_last_link()
	local link = stored[1]
	if not link then
		notify("No stored links")
		return true
	end
	replacer(after_cursor())(format_link(target_from_here(link), link.text))
	forget(link)
	return true
end

---Remove the link under the cursor and keep its text, or its target without one (doom's
---+org/remove-link)
---@return boolean # false when there's no link
function M.remove_link()
	local link = AtCursor.get()
	if not link then
		return false
	end
	if link.is_other then
		notify(CANT_CHANGE)
		return true
	end
	local has_text = link.text and link.text ~= ""
	replacer(link.range)(has_text and link.text or link.target or "")
	vim.api.nvim_win_set_cursor(0, { link.range[1] + 1, link.range[2] })
	return true
end

---Ask for an ID for the heading, paragraph or list item under the cursor, and add it
---@return boolean # false when there's none
function M.create_id()
	local block = Ids.block_at_cursor()
	if not block then
		return false
	end
	local existing = Ids.find(block)
	if existing then
		notify("Already has an ID: " .. existing, vim.log.levels.INFO)
		return true
	end
	if not Ids.can_mark(block) then
		local what = block.is_heading and "a heading" or "text"
		notify(("IDs of the %q style can't be on %s, see link.id_style"):format(Config.options.id_style, what))
		return true
	end
	local add = if_unchanged(function(id)
		local problem = Ids.problem_with(id)
		if problem then
			notify(problem)
		else
			Ids.add(block, id)
		end
	end)
	ask("ID: ", Ids.suggest(block), function(id)
		if id ~= "" then
			add(id)
		end
	end)
	return true
end

return M
