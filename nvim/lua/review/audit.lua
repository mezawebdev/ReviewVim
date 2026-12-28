local api = vim.api
local M = {}

function M.workspace_file(buf)
  return vim.bo[buf].buftype == "" and vim.startswith(api.nvim_buf_get_name(buf), require("review").root .. "/")
end

function M.lock(buf)
  if not buf or not api.nvim_buf_is_valid(buf) then return end
  vim.bo[buf].readonly = true
  vim.bo[buf].modifiable = false
  if vim.b[buf].review_locked then return end
  vim.b[buf].review_locked = true
  -- Normal mode only: keep text objects like viw and yap available.
  for _, key in ipairs({ "i", "I", "a", "A", "o", "O", "R" }) do
    vim.keymap.set("n", key, function()
      api.nvim_echo({ { "Review mode · read-only", "ModeMsg" } }, false, {})
    end, { buffer = buf, desc = "which_key_ignore" })
  end
end

function M.setup()
  -- 'readonly' alone permits in-memory edits. Lock file buffers, not input
  -- widgets: the terminal, search and Snacks prompts still need text input.
  vim.o.write = false
  for _, mode in ipairs({ "n", "x" }) do
    for _, key in ipairs({ "gra", "grn" }) do
      if vim.fn.maparg(key, mode) ~= "" then vim.keymap.del(mode, key) end
    end
  end
  api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "BufWinEnter" }, {
    callback = function(event)
      -- Definitions may also jump into libraries outside the checkout.
      -- Gitsigns normally makes its index revision an editable acwrite buffer.
      if vim.bo[event.buf].buftype == "" or vim.startswith(api.nvim_buf_get_name(event.buf), "gitsigns://") then
        M.lock(event.buf)
      end
    end,
  })
end

return M
