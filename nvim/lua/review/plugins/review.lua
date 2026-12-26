local decorations = require("review.decorations")

return {
  {
    "esmuellert/codediff.nvim",
    enabled = not vim.env.REVIEW_SETUP,
    lazy = false,
    opts = {
      explorer = {
        view_mode = "tree", untracked = "no",
        formatters = { file = decorations.file, folder = decorations.folder, group = decorations.summary },
        icons = { folder_closed = "󰉋", folder_open = "󰝰" },
        line_stats = { enabled = true },
      },
    },
    config = function(_, opts)
      require("codediff").setup(opts)
      require("review").setup()
    end,
  },
  {
    "lewis6991/gitsigns.nvim",
    -- Replace LazyFile: Git driver checks must finish before attachment.
    event = function() return { "User ReviewGitReady" } end,
    opts = function(_, opts)
      opts.on_attach = nil -- review.navigation provides read-only Git mappings
      opts.attach_to_untracked = false
      opts.gh = false
    end,
  },
  { "folke/which-key.nvim", opts = { spec = { { "<leader>r", group = "Review" } } } },
}
