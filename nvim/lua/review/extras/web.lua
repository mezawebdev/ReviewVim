-- Optional preset for Vue and JS/TS. Imported by the demo or a user's
-- lua/plugins/*.lua, never by the default review profile.
local tools = require("review.tools")

return {
  -- Don't let an empty response from vue_ls hide documentation from vtsls.
  { "folke/noice.nvim", opts = { lsp = { hover = { silent = true } } } },
  {
    "neovim/nvim-lspconfig",
    opts = { servers = tools.servers() },
  },
  {
    "mfussenegger/nvim-lint",
    enabled = true,
    lazy = false,
    config = tools.setup_lint,
    keys = {
      { "<leader>rl", tools.lint, desc = "ESLint current file" },
      { "<leader>rt", function() tools.typecheck(require("review")) end, desc = "Check project types" },
      { "<leader>rq", "<cmd>botright copen 8<cr>", desc = "Check results" },
    },
  },
}
