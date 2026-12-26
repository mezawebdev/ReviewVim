-- Only the motions that differ from LazyVim's defaults.
local M = {}

function M.setup(map, explore)
  -- Use a buffer id so an alternate revision URI isn't treated as a filename.
  local function alternate()
    local buf = vim.fn.bufnr("#")
    if buf > 0 and vim.fn.buflisted(buf) == 1 then vim.cmd.buffer(buf) end
  end
  map("<leader>bb", alternate, "Switch to Other Buffer")
  map("<leader>`", alternate, "Switch to Other Buffer")

  local diff = require("review.diff")
  for _, prefix in ipairs({ "[", "]" }) do
    local forward = prefix == "]"
    local label = forward and "Next " or "Prev "
    local dir = forward and "next" or "prev"
    local move = forward and "goto_next_" or "goto_previous_"
    vim.keymap.set({ "n", "o", "x" }, prefix .. "c", function()
      if vim.wo.diff then return vim.cmd.normal({ prefix .. "c", bang = true }) end
      if vim.fn.mode() == "n" and diff.hunk(dir) then return end
      require("nvim-treesitter-textobjects.move")[move .. "start"]("@class.outer", "textobjects")
    end, { desc = label .. "Hunk / Class" })
    vim.keymap.set({ "o", "x" }, prefix .. "F", function()
      require("nvim-treesitter-textobjects.move")[move .. "end"]("@function.outer", "textobjects")
    end, { desc = label .. "Function End" })
    map(prefix .. "h", function()
      if vim.wo.diff then return vim.cmd.normal({ prefix .. "c", bang = true }) end
      if not diff.hunk(dir) then require("gitsigns").nav_hunk(dir) end
    end, label .. "Hunk")
    map(prefix .. "H", function()
      local edge = forward and "last" or "first"
      if not diff.hunk(edge) then require("gitsigns").nav_hunk(edge) end
    end, forward and "Last Hunk" or "First Hunk")
  end
  vim.keymap.set({ "o", "x" }, "ih", ":<C-u>Gitsigns select_hunk<cr>", { desc = "Select Hunk", silent = true })
  map("<leader>ghp", explore(function() require("gitsigns").preview_hunk_inline() end), "Preview Hunk Inline")
  map("<leader>ghb", explore(function() require("gitsigns").blame_line({ full = true }) end), "Blame Line")
  map("<leader>ghB", explore(function() require("gitsigns").blame() end), "Blame Buffer")
  map("<leader>ghd", explore(function()
    -- Gitsigns publishes the branch before it has read the index contents.
    if not (vim.b.gitsigns_status_dict or {}).added then return vim.notify("Git index is not available yet") end
    require("gitsigns").diffthis()
  end), "Diff This")
  map("<leader>ghD", explore(function() require("gitsigns").diffthis("~") end), "Diff This ~")
end

return M
