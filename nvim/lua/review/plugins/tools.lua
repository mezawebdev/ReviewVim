return {
  {
    "mason-org/mason.nvim",
    enabled = vim.env.REVIEW_SETUP == "1",
    cmd = { "MasonInstall", "MasonUninstall", "MasonUpdate", "MasonLog" },
    opts = function(_, opts)
      opts.ensure_installed = {}
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    lazy = false,
    opts = function(_, opts)
      opts.install_dir = vim.env.REVIEW_SITE
      opts.ensure_installed = {} -- parsers are compiled during installation
      opts.folds.enable = false -- review controls unchanged context
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter-textobjects",
    opts = function(_, opts)
      -- Buffer-local motions otherwise shadow review navigation.
      local keys = opts.move.keys
      keys.goto_next_start["]c"], keys.goto_previous_start["[c"] = nil, nil
      keys.goto_next_end["]F"], keys.goto_previous_end["[F"] = nil, nil
    end,
  },
  {
    "neovim/nvim-lspconfig",
    opts = function(_, opts)
      -- Keep servers declared by extras. The distribution doesn't require
      -- lua_ls, and Review supplies navigation instead of editing actions.
      opts.servers.lua_ls = nil
      opts.servers["*"].keys = nil
      opts.folds.enabled = false
    end,
  },
  { "mfussenegger/nvim-lint", enabled = false },
}
