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
  vim.list_extend(lines, { "", "   Enter      Open file or folder", "   Space e    Toggle project tree",
    "   Space ff   Find a file", "   Space sk   Search keybindings", "   :qa        Quit" })
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

function M.path(buf)
  if vim.b[buf].review_path then return vim.b[buf].review_path end
  if require("review.audit").workspace_file(buf) then
    return vim.fs.relpath(M.root, api.nvim_buf_get_name(buf))
  end
end

local started = false

local function ready(err, files, range, edits)
  if err then
    if started then return vim.notify("Review refresh failed: " .. err, vim.log.levels.WARN) end
    return landing("Git diff failed: " .. err)
  end
  local diff, explorer = require("review.diff"), require("review.explorer")
  local old_head = M.head
  local rebased = range and range.ancestor ~= M.ancestor
  local changed = rebased or #files ~= #M.files
  if range then
    changed = changed or range.head ~= M.head or range.branch ~= M.branch
    for key, value in pairs(range) do M[key] = value end
    if not old_head then api.nvim_exec_autocmds("User", { pattern = "ReviewGitReady", modeline = false }) end
  end
  local by_path = {}
  for i, file in ipairs(files) do
    local old = M.by_path[file.path]
    -- A partial commit can replace the base blob without changing any
    -- worktree metadata or even the number of inserted and deleted lines.
    if not rebased and old and old.status == file.status and old.mode == file.mode
      and old.old_mode == file.old_mode and old.old_path == file.old_path
      and old.link == file.link and old.stamp == file.stamp and vim.deep_equal(old.line_stats, file.line_stats) then
      if old.index ~= i then changed = true end
      files[i] = old
    else
      changed = true
    end
    files[i].index = i
    by_path[file.path] = files[i]
  end
  if started and M.watch then diff.checktime() end
  if range then
    require("review.activity").update(M, range.head, edits)
    if M.on_head and range.head ~= old_head then M.on_head(range.head) end
  end
  if started and not changed then return end
  if M.on_scan then M.on_scan(files, by_path, not started or old_head ~= M.head) end
  M.files, M.by_path = files, by_path
  M.status = nil
  require("review.decorations").index(files)
  local result = { unstaged = files, staged = {}, conflicts = {} }
  if #files == 0 then
    local message = M.head and ((M.snapshot and "No committed changes against " or "No changes against ") .. M.base)
      or "Browsing project before the first commit"
    landing(message .. (M.head and M.watch and "\nWatching for saved changes…" or ""))
  end
  local initial = not started
  if started then
    diff.update()
    explorer.update(result)
    require("review.dashboard").changed()
  else
    started = true
    if M.head and not M.watch then require("review.activity").latest(M) end
    diff.setup()
    explorer.setup(result)
  end
  -- An empty review starts in All files. Populate the unused pane on the
  -- first save without moving focus out of the tree or replacing a file.
  local win = M.landing_win
  if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= M.landing then return end
  if initial and api.nvim_get_current_win() ~= win then return end
  if files[1] then
    api.nvim_win_call(win, function() diff.open(files[1], vim.env.REVIEW_LAYOUT == "side-by-side") end)
  end
  if initial then
    require("review.dashboard").setup()
    explorer.project(M.root, #files == 0)
  end
end

local function compare()
  if M.head then
    api.nvim_exec_autocmds("User", { pattern = "ReviewGitReady", modeline = false })
    landing("Opening " .. M.branch .. " → " .. M.base .. "…")
  end
  require("review.changes").start(M, ready)
end

function M.setup()
  M.landing = api.nvim_get_current_buf()
  M.landing_win = api.nvim_get_current_win()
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
