-- What a link to a heading has after the #, when the heading has no ID
local Config = require("mdorg.link.config")

local M = {}

---@param text string
---@param change fun(text: string): string
---@return string # changed, except for the code spans
local function outside_code(text, change)
	local parts, init = {}, 1
	while true do
		local first, last = text:find("(`+).-%1", init)
		parts[#parts + 1] = change(text:sub(init, (first or 0) - 1))
		if not first then
			return table.concat(parts)
		end
		parts[#parts + 1] = text:sub(first, last)
		init = last + 1
	end
end

---@param text string
---@return string
local function without_links_and_tags(text)
	text = text:gsub("!?%[([^%[%]]*)%]%b()", "%1") -- [text](url)
	text = text:gsub("!?%[([^%[%]^][^%[%]]*)%]%[[^%[%]]*%]", "%1") -- [text][ref], but not [^1][^2]
	text = text:gsub("%[%[[^%[%]|]*|([^%[%]]*)%]%]", "%1") -- [[note|text]]
	text = text:gsub("%[%[([^%[%]]*)%]%]", "%1") -- [[note]]
	return (text:gsub("</?%a[^<>]*>", ""))
end

---@param text string
---@return string
local function without_underscore_emphasis(text)
	return (text:gsub("%f[%w_]_+(%S.-)_+%f[^%w_]", "%1"))
end

---Heading text as rendered: links and html tags are gone
---@param text string
---@return string
function M.plain_text(text)
	return vim.trim(outside_code(text, without_links_and_tags))
end

---@param char string
---@return boolean
local function is_word_character(char)
	if #char == 1 then
		return char:match("[%w_-]") ~= nil
	end
	-- 0 is blank, 1 punctuation, 3 emoji; scripts have classes of their own
	local class = vim.fn.charclass(char)
	return class == 2 or class > 3
end

---@param text string
---@return string
local function github_slug(text)
	-- other markup is punctuation, which isn't in the slug anyway
	text = outside_code(M.plain_text(text), without_underscore_emphasis)
	local slug = {}
	for _, char in ipairs(vim.fn.split(vim.fn.tolower(text), "\\zs")) do
		if char == " " then
			slug[#slug + 1] = "-"
		elseif is_word_character(char) then
			slug[#slug + 1] = char
		end
	end
	return table.concat(slug)
end

---@param headings string[] texts of the document's headings, up to the one the slug is for
---@return string # with a number if an earlier heading has the same one
function M.github(headings)
	local used, slug = {}, ""
	for _, text in ipairs(headings) do
		local base, number = github_slug(text), 0
		slug = base
		while used[slug] do
			number = number + 1
			slug = base .. "-" .. number
		end
		used[slug] = true
	end
	return slug
end

---@param headings string[] texts of the document's headings, up to the one the slug is for
---@return string
function M.of(headings)
	local style, text = Config.options.slug, headings[#headings]
	if style == "github" then
		return M.github(headings)
	elseif type(style) == "function" then
		return style(text)
	end
	-- markdown-oxide compares the text as written, with only this changed
	return (vim.fn.tolower(text):gsub(" ", "-"))
end

return M
