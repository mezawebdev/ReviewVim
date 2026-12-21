vim.g.mapleader = " "
vim.g.maplocalleader = "\\"
-- Override checkout-level hooks for every Git subprocess, including plugins.
vim.env.GIT_CONFIG_COUNT = "2"
vim.env.GIT_CONFIG_KEY_0 = "core.fsmonitor"
vim.env.GIT_CONFIG_VALUE_0 = "false"
vim.env.GIT_CONFIG_KEY_1 = "core.hooksPath"
vim.env.GIT_CONFIG_VALUE_1 = "/dev/null"
vim.o.exrc = false
vim.o.modeline = false
vim.o.swapfile = false
vim.o.hidden = true
vim.o.confirm = true
vim.o.ignorecase = true
vim.o.smartcase = true
vim.o.updatetime = 250
vim.o.timeoutlen = 400
vim.o.splitright = true
vim.o.splitbelow = true
vim.o.number = true
vim.o.signcolumn = "yes"
vim.o.wrap = false
vim.o.cursorline = true
vim.o.scrolloff = 4
vim.o.termguicolors = true
vim.o.showmode = false
vim.o.showtabline = 0
vim.o.laststatus = 3
vim.o.expandtab = true
vim.o.shiftwidth = 2
vim.o.tabstop = 2
vim.opt.fillchars = { eob = " ", fold = " " }
vim.opt.runtimepath:prepend("/opt/site")
vim.opt.packpath:prepend("/opt/site")
vim.cmd.packloadall()

require("mini.icons").setup()
require("tokyonight").setup({ style = "night", styles = { sidebars = "dark" } })
vim.cmd.colorscheme("tokyonight")
require("snacks").setup({
  picker = {
    enabled = true,
    sources = {
      files = { hidden = true, exclude = { ".git", "node_modules" } },
      grep = { hidden = true, exclude = { ".git", "node_modules" } },
    },
  },
  terminal = { enabled = true, win = { position = "bottom", height = 0.33 } },
  notifier = { enabled = true, timeout = 3500 },
})
require("which-key").setup({ delay = 300 })
require("review").setup()
