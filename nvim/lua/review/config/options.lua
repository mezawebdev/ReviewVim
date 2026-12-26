-- Applied after LazyVim's defaults.
vim.g.autoformat = false
vim.o.autowrite = false
vim.o.swapfile = false
vim.o.undofile = false
vim.o.clipboard = "" -- yanks go to the host via OSC 52
vim.o.autoread = true
vim.opt.diffopt:append("hiddenoff")
vim.filetype.add({ pattern = { [".*%.blade%.php"] = "blade" } })
