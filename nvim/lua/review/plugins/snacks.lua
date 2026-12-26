local git_keys = { ["<Tab>"] = false, ["<c-r>"] = false }

return {
  "folke/snacks.nvim",
  -- No checkout edits, scratch sessions, or online GitHub pickers.
  keys = {
    { "<leader>.", false }, { "<leader>S", false }, { "<leader>dps", false },
    { "<leader>gi", false }, { "<leader>gI", false }, { "<leader>gp", false }, { "<leader>gP", false },
    { "<leader>su", false }, { "<leader>fp", false },
  },
  opts = {
    dashboard = { enabled = false },
    picker = {
      sources = {
        git_diff = { win = { input = { keys = git_keys } } },
        git_status = { win = { input = { keys = git_keys } } },
        explorer = {
          exclude = { ".git" },
          format = require("review.decorations").project, git_status_open = true,
          icons = { git = { enabled = false } },
          formatters = { file = { git_status_hl = false } },
          actions = { review_toggle = function() require("review.explorer").toggle() end },
          win = { list = { keys = {
            M = "toggle_maximize", o = "confirm", q = "close", t = "review_toggle",
            ["<Tab>"] = false, ["<S-Tab>"] = false,
            a = false, d = false, r = false, c = false, m = false, p = false,
          } } },
        },
      },
    },
  },
}
