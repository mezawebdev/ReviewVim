if vim.env.REVIEW_CLEAN then
  -- Hide the whole profile, including lazyvim.json, after/ and Mason tools.
  local empty = vim.fn.tempname()
  vim.env.XDG_CONFIG_HOME, vim.env.XDG_DATA_HOME = empty, empty
end
vim.opt.rtp:prepend(vim.env.REVIEW_RUNTIME)
-- LuaJIT otherwise searches the checkout for missing plugin modules.
package.path = package.path:gsub("%./%?%.lua;", "")
package.cpath = package.cpath:gsub("%./%?%.so;", "")

-- Override checkout-level hooks for every Git subprocess, including plugins.
vim.env.GIT_OPTIONAL_LOCKS = "0"
vim.env.GIT_TERMINAL_PROMPT = "0"
vim.env.VSCODE_DIFF_NO_AUTO_INSTALL = "1"
if not vim.env.REVIEW_SETUP then vim.env.GIT_NO_LAZY_FETCH = "1" end
vim.env.GIT_CONFIG_COUNT = "2"
vim.env.GIT_CONFIG_KEY_0 = "core.fsmonitor"
vim.env.GIT_CONFIG_VALUE_0 = "false"
vim.env.GIT_CONFIG_KEY_1 = "core.hooksPath"
vim.env.GIT_CONFIG_VALUE_1 = "/dev/null"
vim.o.exrc = false
vim.o.modeline = false
if not vim.env.REVIEW_SETUP then require("review.audit").setup() end
require("review.config.lazy")
