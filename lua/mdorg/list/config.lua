local M = {}

---@alias mdorg.CheckboxState "unchecked" | "checked" | "partial"

---What toggling an item with checkboxes below it does: "toggle" sets them too, "deny" leaves it
---as it is, "ignore" sets only the item, until something below it changes
---@alias mdorg.ParentToggle "toggle" | "deny" | "ignore"

---@class mdorg.ListConfig
---@field skip_leading_statcookies? boolean leave `- [/] text` alone, some use it as a checkbox
---@field statcookies? mdorg.StatcookiesConfig
---@field checkboxes? mdorg.CheckboxesConfig|false false turns off toggling, parent updates and statcookies
---@field on_parent_toggle? mdorg.ParentToggle

---@class mdorg.StatcookiesConfig
---@field fraction? string character between the numbers: "/" for [/] and [1/3]
---@field percent? string character after the number: "%" for [%] and [33%]

--- A character or a list of them: all are read, the first one is written
---@class mdorg.CheckboxesConfig
---@field unchecked? string|string[]
---@field checked? string|string[]
---@field partial? string|string[]

---@type mdorg.ListConfig
M.defaults = {
	skip_leading_statcookies = false,
	statcookies = { fraction = "/", percent = "%" },
	checkboxes = { unchecked = " ", checked = { "x", "X" }, partial = "-" },
	on_parent_toggle = "toggle",
}

M.options = M.defaults

local STATES = { "unchecked", "checked", "partial" }
local PARENT_TOGGLES = { "toggle", "deny", "ignore" }

---@param setting string
---@return string[]
local function characters(setting)
	-- turned off, they're still recognized: new items get one, textobjects leave it out
	local value = (M.options.checkboxes or M.defaults.checkboxes)[setting]
	return type(value) == "table" and value or { value }
end

---Add characters to the ones in use, each can mean only one thing
---@param used table<string, string> character -> setting
---@param setting string
---@param values string[]
local function claim(used, setting, values)
	if #values == 0 then
		error(("mdorg: list.%s is empty"):format(setting), 0)
	end
	for _, value in ipairs(values) do
		if type(value) ~= "string" or vim.fn.strchars(value) ~= 1 or value:match("[%[%]\n]") then
			error(("mdorg: list.%s has to be one character, got %s"):format(setting, vim.inspect(value)), 0)
		end
		if used[value] then
			error(("mdorg: list.%s and list.%s are both %q"):format(used[value], setting, value), 0)
		end
		used[value] = setting
	end
end

local function validate()
	local boxes = {}
	for _, state in ipairs(STATES) do
		claim(boxes, "checkboxes." .. state, characters(state))
	end
	local cookies = {}
	for _, kind in ipairs({ "fraction", "percent" }) do
		local value = M.options.statcookies[kind]
		claim(cookies, "statcookies." .. kind, { value })
		if value:match("%d") then
			error(("mdorg: list.statcookies.%s can't be a digit"):format(kind), 0)
		end
	end
	local on_parent_toggle = M.options.on_parent_toggle
	if not vim.tbl_contains(PARENT_TOGGLES, on_parent_toggle) then
		local allowed = table.concat(PARENT_TOGGLES, ", ")
		error(("mdorg: list.on_parent_toggle is one of %s, got %s"):format(allowed, vim.inspect(on_parent_toggle)), 0)
	end
end

---@param opts? mdorg.ListConfig
function M.setup(opts)
	local previous = M.options
	M.options = vim.tbl_deep_extend("force", {}, M.defaults, opts or {})
	local ok, problem = pcall(validate)
	if not ok then
		M.options = previous
		error(problem, 0)
	end
end

---@return boolean
function M.has_checkboxes()
	return M.options.checkboxes ~= false
end

---@param char string what's in the brackets
---@return mdorg.CheckboxState? nil when it isn't a checkbox
function M.state_of(char)
	for _, state in ipairs(STATES) do
		if vim.tbl_contains(characters(state), char) then
			return state
		end
	end
end

---@param state mdorg.CheckboxState
---@return string
function M.box(state)
	return "[" .. characters(state)[1] .. "]"
end

return M
