-- LazyVim supplies window, buffer, search, diagnostic and terminal mappings.
-- Remove editing actions, including save in insert mode (picker prompts).
local function unmap(modes, keys)
  for _, mode in ipairs(modes) do
    for _, key in ipairs(keys) do
      if vim.fn.maparg(key, mode) ~= "" then vim.keymap.del(mode, key) end
    end
  end
end
unmap({ "n", "x", "i", "s" }, { "<C-s>" })
unmap({ "n", "v", "i" }, { "<A-j>", "<A-k>" })
unmap({ "n", "x" }, { "<leader>cf", "<leader>gB", "<localleader>r" })
unmap({ "n" }, { "<leader>uf", "<leader>uF", "<leader>fn", "gco", "gcO", "<leader>gg", "<leader>gG" })

local map = vim.keymap.set
map("n", "<Esc>", function()
  if package.loaded["noice.lsp.docs"] then require("noice.lsp.docs").on_close() end
  local preview = vim.b.lsp_floating_preview
  if preview and vim.api.nvim_win_is_valid(preview) then vim.api.nvim_win_close(preview, true) end
  vim.cmd.nohlsearch()
  vim.api.nvim_echo({}, false, {})
end, { desc = "Dismiss preview and clear search" })
if not vim.env.REVIEW_SETUP then require("review.keys").setup(require("review")) end
