local site = assert(vim.env.REVIEW_SITE)
for _, doc in ipairs(vim.fn.glob(site .. "/lazy/*/doc", false, true)) do
  if vim.fn.filereadable(doc .. "/tags") == 0 then vim.cmd("silent! helptags " .. vim.fn.fnameescape(doc)) end
end
vim.opt.runtimepath:prepend(site .. "/lazy/nvim-treesitter")
local ts = require("nvim-treesitter")
local languages = {
  "vue", "typescript", "tsx", "javascript", "html", "css", "scss",
  "json", "yaml", "toml", "php", "blade", "java",
}
ts.setup({ install_dir = site })
vim.opt.runtimepath:prepend(site)
ts.install(languages):wait(300000)
for _, lang in ipairs(languages) do
  assert(vim.treesitter.language.add(lang), "Missing parser for " .. lang)
  assert(vim.treesitter.query.get(lang, "highlights"), "Missing queries for " .. lang)
end
