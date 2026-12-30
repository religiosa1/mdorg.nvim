-- Hydra-style edit mode: hjkl keep calling an action until any other key, which exits and
-- then runs as usual (<Esc> just exits). For terminals and multiplexers that take M-hjkl.
local M = {}

local directions = { h = "left", j = "down", k = "up", l = "right" }

---@param label string
---@param action fun(direction: Direction)
function M.start(label, action)
	-- render-markdown's decorations lag behind the edits: show raw text meanwhile
	local render = package.loaded["render-markdown"]
	local was_rendered = render and render.get(vim.api.nvim_get_current_buf())
	if was_rendered then
		render.buf_disable()
	end

	local start_tick = vim.b.changedtick
	local ok, err = pcall(function()
		while true do
			vim.api.nvim_echo({ { label .. ": hjkl, any other key exits", "ModeMsg" } }, false, {})
			-- plain :redraw leaves the terminal cursor where it was while getcharstr waits
			vim.api.nvim__redraw({ cursor = true, valid = true, flush = true })
			local got_key, key = pcall(vim.fn.getcharstr)
			if not got_key then -- <C-c>
				return
			end
			local direction = directions[key]
			if not direction then
				if key ~= vim.keycode("<Esc>") then
					vim.api.nvim_feedkeys(key, "m", false)
				end
				return
			end
			-- whole session is one undo step; only join once we've changed something,
			-- or the first edit would merge into the user's previous change
			if vim.b.changedtick ~= start_tick then
				vim.cmd.undojoin()
			end
			action(direction)
		end
	end)

	vim.api.nvim_echo({ { "" } }, false, {})
	if was_rendered then
		render.buf_enable()
	end
	if not ok then
		error(err, 0)
	end
end

return M
