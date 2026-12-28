local api, state = vim.api, require("review")
local inline = require("codediff.ui.inline").ns_inline

local function await(label, condition)
  assert(vim.wait(7000, condition, 25), vim.inspect({ label, state.status, state.head, state.ancestor, vim.v.errmsg }))
end

local function git(...)
  local result = vim.system({ "git", ... }, { cwd = state.root }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end

local function check()
  assert(vim.uv.fs_realpath(vim.env.REVIEW_WRITER) == state.root)
  await("open dirty file", function() return state.path(0) == "tracked.txt" end)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local function marks() return api.nvim_buf_get_extmarks(buf, inline, 0, -1, { details = true }) end
  await("initial diff", function() return #marks() > 0 end)
  local function original()
    for _, w in ipairs(api.nvim_list_wins()) do
      local b = api.nvim_win_get_buf(w)
      if vim.b[b].review_base then return api.nvim_buf_get_lines(b, 0, 1, false)[1] end
    end
  end
  require("review.diff").layout()
  assert(original() == "baseline", "local review included committed branch changes")
  require("review.explorer").changes(false)
  local function sidebar()
    for _, w in ipairs(api.nvim_list_wins()) do
      if vim.bo[api.nvim_win_get_buf(w)].filetype == "codediff-explorer" then return w end
    end
  end
  local tree = assert(sidebar())
  local function count(n) return vim.wo[tree].winbar:find("Changes (" .. n .. ")", 1, true) end
  assert(count(1))

  -- The working file, mtime, status and line counts all stay the same.
  git("commit", "-qm", "commit only the staged version")
  local head = git("rev-parse", "HEAD")
  await("partial commit updates base pane", function()
    return state.head == head and state.ancestor == head and original() == "committed"
  end)
  assert(vim.wo[win].diff and vim.fn.getline(1) == "remaining" and count(1))
  require("review.diff").layout()
  await("new inline baseline", function() return vim.inspect(marks()):find("committed", 1, true) end)

  git("commit", "-qam", "commit remaining changes")
  head = git("rev-parse", "HEAD")
  await("clean review", function()
    return state.head == head and #state.files == 0 and count(0) and #marks() == 0
  end)
  assert(api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf)
  assert(vim.fn.getline(1) == "remaining" and not require("review.dashboard").current().impact.file)
  assert(vim.fn.writefile({ "next save" }, "tracked.txt") == 0)
  await("next save compared with new HEAD", function()
    return count(1) and vim.fn.getline(1) == "next save" and vim.inspect(marks()):find("remaining", 1, true)
  end)
  require("review.diff").layout()
  assert(original() == "remaining")
  git("commit", "-qam", "finish in split view")
  await("close clean comparison", function() return count(0) and not vim.wo[win].diff and not original() end)
  git("switch", "-q", "main")
  await("switch branches", function()
    return state.branch == "main" and vim.fn.getline(1) == "initial" and #marks() == 0 and count(0)
  end)
  git("rm", "-q", "tracked.txt")
  git("commit", "-qm", "remove the open file")
  head = git("rev-parse", "HEAD")
  await("committed deletion", function()
    return state.head == head and count(0) and vim.b.review_missing and vim.fn.getline(1):find("File absent")
  end)
  git("switch", "-q", "feature")
  await("return to a branch containing the file", function()
    return state.branch == "feature" and not vim.b.review_path and vim.fn.getline(1) == "next save" and count(0)
  end)
end

api.nvim_create_autocmd("VimEnter", {
  once = true, callback = function() api.nvim_exec_autocmds("UIEnter", {}) end,
})
vim.schedule(function()
  local ok, err = xpcall(check, debug.traceback)
  if not ok or vim.v.errmsg ~= "" then
    print("FAIL watch_head", err, vim.v.errmsg)
    vim.cmd("cquit 1")
  end
  print("PASS watch_head")
  vim.cmd("qa!")
end)
