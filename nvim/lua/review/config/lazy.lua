local site = vim.env.REVIEW_SITE
local bundled = site .. "/lazy"
local config = vim.fn.stdpath("config")
local data = vim.fn.stdpath("data")
local setup = vim.env.REVIEW_SETUP == "1"
vim.opt.rtp:prepend(bundled .. "/lazy.nvim")
vim.env.PATH = data .. "/mason/bin:" .. site .. "/tools/node_modules/.bin:" .. vim.env.PATH

-- LazyVim fires these hooks between its defaults and the user's config.*.
for _, name in ipairs({ "options", "autocmds", "keymaps" }) do
  vim.api.nvim_create_autocmd("User", {
    pattern = "LazyVim" .. name:gsub("^.", string.upper) .. "Defaults",
    once = true,
    callback = function() require("review.config." .. name) end,
  })
end

local spec = {
  { "LazyVim/LazyVim", import = "lazyvim.plugins" },
  { import = "review.plugins" },
}
if vim.env.REVIEW_DEMO == "1" then
  spec[#spec + 1] = { import = "review.extras.web" }
end
if vim.fn.glob(config .. "/lua/plugins/*.lua") ~= "" or vim.uv.fs_stat(config .. "/lua/plugins.lua") then
  spec[#spec + 1] = { import = "plugins" }
end

-- A personal spec may add servers, but opening a review never opts into them.
if not require("review").trusted then
  spec[#spec + 1] = { "neovim/nvim-lspconfig", enabled = false }
  spec[#spec + 1] = { "mfussenegger/nvim-lint", enabled = false }
end

require("lazy").setup({
  spec = spec,
  -- Treat the locked distribution as local plugins. Only additions belong to
  -- the user's lazy root and lockfile; :Lazy sync cannot update the base.
  dev = { path = bundled, patterns = { "" }, fallback = true },
  root = data .. "/lazy",
  -- Never evaluate a PR's .lazy.lua, even with --trust.
  local_spec = false,
  install = { missing = setup },
  checker = { enabled = false },
  change_detection = { enabled = false },
  pkg = { enabled = false },
  rocks = { enabled = false },
  performance = { rtp = { paths = { vim.env.REVIEW_RUNTIME, site } } },
})

if setup then
  LazyVim.on_very_lazy(function() require("lazy").show() end)
end
