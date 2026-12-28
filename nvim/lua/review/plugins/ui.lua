return {
  {
    "LazyVim/LazyVim",
    opts = { news = { lazyvim = false, neovim = false } },
    init = function()
      vim.api.nvim_create_autocmd({ "VimEnter", "ColorScheme" }, {
        callback = require("review.decorations").colors,
      })
    end,
  },
  {
    "akinsho/bufferline.nvim",
    opts = function(_, opts)
      table.insert(opts.options.offsets, { filetype = "codediff-explorer" })
    end,
  },
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      if vim.env.REVIEW_SETUP then return end
      opts.options.section_separators = { left = "", right = "" }
      opts.options.component_separators = { left = "", right = "" }
      require("review.ui").statusline(require("review"), opts.sections)
    end,
  },
  {
    "folke/noice.nvim",
    enabled = #vim.api.nvim_list_uis() > 0,
  },
}
