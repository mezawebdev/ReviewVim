local api, state = vim.api, require("review")
local diff = require("review.diff")
local ns = require("codediff.ui.inline").ns_inline
api.nvim_create_autocmd("VimEnter", {
  once = true, callback = function() api.nvim_exec_autocmds("UIEnter", {}) end,
})

local function await(label, fn)
  if not vim.wait(9000, fn, 30) then
    error(vim.inspect({ label, state.status, state.path(0), state.by_path[label], vim.fn.getline(1),
      api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true }), vim.v.errmsg }))
  end
end

local function marked()
  return #api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) > 0
end

local function inspect(path, text)
  local file = assert(state.by_path[path], path)
  diff.open(file)
  await(path, function()
    if state.path(0) ~= path then return false end
    if not text then return true end
    local marks = api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
    return vim.inspect(marks):find(text, 1, true)
  end)
  assert(vim.bo.readonly and not vim.bo.modifiable)
end

local function metadata()
  await("metadata", function() return #state.files == 6 end)
  assert(state.snapshot == (vim.env.SCENARIO == "metadata_snapshot"))
  inspect("link", "Symlink target")
  assert(vim.bo.buftype == "nofile" and vim.fn.getline(1) == "destination")
  diff.layout()
  assert(vim.wo.diff and vim.fn.getline(1, "$")[1] == "destination")
  local left = vim.fn.win_getid(vim.fn.winnr("h"))
  assert(api.nvim_buf_get_lines(api.nvim_win_get_buf(left), 0, 1, false)[1] == "original")
  diff.layout()
  inspect("newline", "Final newline removed")
  diff.layout()
  assert(vim.wo.winbar:find("Final newline removed", 1, true))
  diff.layout()
  inspect("script", "100644 → 100755")
  inspect("café file")
  assert(state.by_path["café file"].old_path == "before" and vim.fn.getline(1) == "moved")
  inspect("removed")
  assert(state.by_path.removed.status == "D" and vim.bo.buftype == "nofile")
  inspect("binary")
  assert(vim.fn.getline(1):find("Binary file", 1, true))
end

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

local function watch()
  assert(vim.uv.fs_realpath(vim.env.REVIEW_WRITER) == state.root)
  await("empty start", function() return state.status and state.status:find("Watching") end)
  assert(state.watch and state.untracked and not state.snapshot)
  await("focus All files", function() return vim.bo.filetype == "snacks_picker_list" end)
  local tree, win = api.nvim_get_current_win(), state.landing_win
  local function save(path, lines)
    assert(vim.fn.writefile(lines, path .. ".tmp") == 0)
    assert(vim.fn.rename(path .. ".tmp", path) == 0)
  end
  press("<Space>ra")
  assert(vim.bo.filetype == "review-activity" and vim.fn.getline(1):find("Waiting"))
  press("q")
  save("ignore-me", { "ignored" })
  save("original", { "edit", "two" })
  await("first save", function()
    local buf = api.nvim_win_get_buf(win)
    return state.path(buf) == "original" and #api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) > 0
  end)
  assert(api.nvim_get_current_win() == tree)
  api.nvim_set_current_win(win)
  assert(#state.files == 1 and state.by_path.original.line_stats.insertions == 2)
  local buf = api.nvim_get_current_buf()
  api.nvim_win_set_cursor(win, { 2, 0 })
  press("<Space>ra")
  assert(vim.fn.line("$") == 1 and vim.fn.getline(1):find("Modified +original"))
  save("original", { "EDIT", "two" })
  await("same-size save in activity", function()
    return vim.bo.filetype == "review-activity" and vim.fn.line("$") == 2 and vim.fn.getline(1):find("Modified +original")
  end)
  press("q")
  assert(api.nvim_get_current_win() == win and vim.fn.line(".") == 2 and vim.fn.getline(1) == "EDIT")
  -- Keep the refresh queued until Snacks has torn down its matcher.
  local async = require("snacks.picker.util.async")
  local budget = async.BUDGET
  async.BUDGET = 0
  local picker = assert(Snacks.picker.get({ source = "explorer" })[1])
  picker:find()
  assert(picker.finder:running())
  require("review.explorer").changes(false)
  vim.schedule(function() async.BUDGET = budget end)
  save("agent file", { "new" })
  save("original", { "edit", "two", "three" })
  await("atomic replacement + new file", function()
    return state.by_path["agent file"] and state.by_path.original.line_stats.insertions == 3
      and vim.fn.getline(3) == "three"
  end)
  assert(state.by_path["agent file"].status == "??" and #state.files == 2)
  assert(api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf and vim.fn.line(".") == 2)
  local sidebar = vim.fn.win_getid(vim.fn.winnr("h"))
  assert(vim.wo[sidebar].winbar:find("Changes (2)", 1, true))
  assert(table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(sidebar), 0, -1, false)):find("agent file"))
  press("<Space>ra")
  assert(vim.fn.search("Added  *agent file", "cw") > 0)
  press("<CR>")
  await("activity jump", function() return state.path(0) == "agent file" and marked() end)
  assert(api.nvim_get_current_win() == win and not vim.bo.modifiable)
  press("<C-o>")
  assert(api.nvim_get_current_buf() == buf)
  save("original", { "old" })
  assert(vim.fn.delete("agent file") == 0)
  await("revert", function() return #state.files == 0 and not marked() and vim.fn.getline(1) == "old" end)
  assert(vim.fn.delete("original") == 0)
  await("deleted", function() return state.by_path.original and vim.b.review_path == "original" and marked() end)
  save("original", { "restored" })
  await("recreated", function() return vim.bo.buftype == "" and vim.fn.getline(1) == "restored" and marked() end)
  assert(vim.fn.delete("original") == 0)
  await("deleted again", function() return vim.b.review_path == "original" and marked() end)
  save("original", { "old" })
  await("exact restore", function()
    return #state.files == 0 and vim.bo.buftype == "" and vim.fn.getline(1) == "old" and not marked()
  end)
  assert(api.nvim_get_current_win() == win and not vim.bo.modifiable)
  press("<Space>ra")
  local log = table.concat(api.nvim_buf_get_lines(0, 0, -1, false))
  assert(log:find("Reverted +original") and log:find("Deleted +agent file") and not log:find("ignore-me", 1, true), log)
  press("<Esc>")
  save("original", { "committing" })
  await("dirty before commit", function() return marked() and state.by_path.original end)
  local result = vim.system({ "git", "commit", "-qam", "commit watched file" }):wait()
  assert(result.code == 0, result.stderr)
  await("explicit HEAD follows commit", function()
    return #state.files == 0 and not marked() and vim.fn.getline(1) == "committing"
  end)
end

vim.schedule(function()
  local ok, err = xpcall(vim.env.SCENARIO == "watch" and watch or metadata, debug.traceback)
  if not ok or vim.v.errmsg ~= "" then
    print("FAIL", vim.env.SCENARIO, err, vim.v.errmsg)
    vim.cmd("cquit 1")
  end
  print("PASS", vim.env.SCENARIO)
  vim.cmd("qa!")
end)
