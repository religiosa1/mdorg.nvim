local M = {}

---@class RefileConfig
---@field write? boolean write both files after refiling into another file; org-refile leaves them modified
---@field root_markers? string[] markers of the directory searched for targets by `refile({ scope = "dir" })`

---@class MarkdownSubtreeConfig
---@field refile? RefileConfig
---@field insert_heading_respect_content? boolean add new headings after the subtree, not at the cursor (org-insert-heading-respect-content)

---@type MarkdownSubtreeConfig
M.defaults = {
	insert_heading_respect_content = true,
	refile = {
		write = false,
		root_markers = { ".git", ".obsidian" },
	},
}

M.options = M.defaults

---@param opts? MarkdownSubtreeConfig
function M.setup(opts)
	M.options = vim.tbl_deep_extend("force", {}, M.defaults, opts or {})
end

return M
