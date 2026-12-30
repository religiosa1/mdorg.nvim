local M = {}

---How an ID is written: "block" as `^id` ending a paragraph or list item, "html" as
---`<a id="id"></a>`, "attribute" as `{#id}` ending a heading
---@alias mdorg.IdStyle "block" | "html" | "attribute"

---@class mdorg.LinkConfig
---@field goto_definition? fun() opens a note the LSP can resolve, e.g. with a picker
---@field editing? boolean false turns off storing and inserting links, and IDs
---@field id_style? mdorg.IdStyle
---@field create_id? boolean storing a link adds an ID to what it's to
---@field readable_ids? boolean IDs of headings after their text, not random
---@field slug? "oxide"|"github"|fun(heading: string): string what a link to a heading without an ID has after the #
---@field keep_stored? boolean inserting a stored link doesn't remove it from the list

---@type mdorg.LinkConfig
M.defaults = {
	goto_definition = function()
		vim.lsp.buf.definition()
	end,
	editing = true,
	id_style = "block",
	create_id = false,
	readable_ids = true,
	slug = "oxide",
	keep_stored = false,
}

M.options = M.defaults

---@param setting string
---@param value any
---@param allowed string[]
local function check_one_of(setting, value, allowed)
	if not vim.tbl_contains(allowed, value) then
		local names = table.concat(allowed, ", ")
		error(("mdorg: link.%s is one of %s, got %s"):format(setting, names, vim.inspect(value)), 0)
	end
end

---@param opts? mdorg.LinkConfig
function M.setup(opts)
	local options = vim.tbl_extend("force", M.defaults, opts or {})
	check_one_of("id_style", options.id_style, { "block", "html", "attribute" })
	if type(options.slug) ~= "function" then
		check_one_of("slug", options.slug, { "oxide", "github" })
	end
	M.options = options
end

return M
