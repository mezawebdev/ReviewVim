local api = vim.api
local M = {
  trusted = vim.env.REVIEW_TRUST == "1",
  root = vim.fn.getcwd(),
  name = vim.env.REVIEW_NAME or "workspace",
  status = "Resolving branch…",
  files = {},
  by_path = {},
}

local function landing(message)
  M.status = message
  local buf = M.landing
  if not api.nvim_buf_is_valid(buf) then return end
  vim.bo[buf].modifiable = true
  local lines = { "", "   ReviewVim    /    " .. M.name, "" }
  for _, line in ipairs(vim.split(message, "\n", { plain = true })) do
    table.insert(lines, "   " .. line)
  end
  vim.list_extend(lines, { "", "   Space sk   keybindings      Space ff   files      :qa   quit" })
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

function M.path(buf)
  if vim.b[buf].review_path then return vim.b[buf].review_path end
  if require("review.audit").workspace_file(buf) then
    return vim.fs.relpath(M.root, api.nvim_buf_get_name(buf))
  end
end

local function show_project()
  if vim.o.columns >= 110 then require("review.explorer").project(M.root, false) end
end

local function empty(message)
  landing(message)
  require("review.explorer").setup({ unstaged = {}, staged = {}, conflicts = {} })
  if api.nvim_get_current_buf() == M.landing then show_project() end
end

local function ready(err, result)
  if err then return landing("Git diff failed: " .. err) end
  M.files = result.unstaged
  if #M.files == 0 then return empty("No changes against " .. M.base) end
  for i, file in ipairs(M.files) do
    file.index = i
    M.by_path[file.path] = file
  end
  M.status = nil
  require("review.decorations").index(M.files)
  local diff = require("review.diff")
  diff.setup()
  require("review.explorer").setup(result)
  -- Don't steal focus if the user already opened something while Git ran.
  if api.nvim_get_current_buf() == M.landing then
    diff.open(M.files[1], vim.env.REVIEW_LAYOUT == "side-by-side")
    show_project()
  end
  if M.dirty then
    vim.notify(M.snapshot and "Tracked edits excluded • reviewing committed HEAD. Use --live to include edits."
      or "Live review includes tracked edits.", vim.log.levels.WARN)
  end
end

local function compare()
  -- Attach only after checking the repository's Git driver configuration.
  api.nvim_exec_autocmds("User", { pattern = "ReviewGitReady", modeline = false })
  if M.empty and (M.snapshot or not M.dirty) then
    return empty("No committed changes against " .. M.base .. ". Try rvim --base <branch>.")
  end
  landing("Opening " .. M.branch .. " → " .. M.base .. "…")
  local git = require("codediff.core.git")
  if M.snapshot then
    git.get_diff_revisions_with_line_stats(M.ancestor, M.head, M.root, vim.schedule_wrap(ready))
  else
    git.get_diff_revision_with_line_stats(M.ancestor, M.root, vim.schedule_wrap(ready))
  end
end

function M.setup()
  M.landing = api.nvim_get_current_buf()
  vim.b.snacks_main = true
  vim.bo.buftype = "nofile"
  vim.bo.bufhidden = "wipe"
  vim.bo.buflisted = false
  api.nvim_create_autocmd("VimEnter", {
    once = true,
    callback = function()
      landing(M.status)
      require("review.git").resolve(M, compare, landing)
    end,
  })
end

return M
