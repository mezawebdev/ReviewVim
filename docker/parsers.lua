vim.opt.runtimepath:prepend("/opt/site/pack/review/start/nvim-treesitter")
local ts = require("nvim-treesitter")
local languages = { "vue", "typescript", "tsx", "javascript", "html", "css", "json" }
ts.setup({ install_dir = "/opt/site" })
ts.install(languages):wait(300000)
for _, lang in ipairs(languages) do
  assert(vim.treesitter.language.add(lang), "Missing parser for " .. lang)
  assert(vim.treesitter.query.get(lang, "highlights"), "Missing queries for " .. lang)
end
