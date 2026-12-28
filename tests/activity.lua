local api, state = vim.api, require("review")
local scenario = vim.env.SCENARIO
local function feed()
  local dock = require("review.dashboard").current()
  return dock and api.nvim_buf_get_lines(dock.activity.buf, 0, -1, false) or {}
end

local function expect(paths)
  local function matches()
    local lines = feed()
    if #lines ~= #paths then return false end
    for i, path in ipairs(paths) do
      if not vim.endswith(lines[i], path) then return false end
    end
    return true
  end
  assert(vim.wait(6000, matches, 30), vim.inspect({ scenario, feed(), vim.v.errmsg }))
end

local function check()
  if scenario == "commits" then
    expect({ "second" })
    local dock = require("review.dashboard").current()
    api.nvim_set_current_win(dock.activity.win)
    api.nvim_feedkeys(vim.keycode("<CR>"), "mx", false)
    assert(vim.wait(3000, function() return state.path(0) == "second" end))
    assert(vim.b.review_path and vim.fn.getline(1) == "committed")
    return
  end
  if scenario == "backfill" then
    expect({ "z new", "second" })
    assert(feed()[1]:find("Added") and feed()[2]:find("Modified"))
    assert(vim.fn.writefile({ "live save" }, "second") == 0)
    expect({ "second", "z new", "second" })
    return
  end
  if scenario == "restored" then
    expect({ "second", "z new", "second" })
    local cache = require("review.history").path(state)
    assert(vim.fn.getfperm(cache) == "rw-------")
    local data = table.concat(vim.fn.readfile(cache, "b"), "\n")
    assert(not data:find("live save") and not data:find("local content"))
    return
  end
  if scenario == "offline" then
    expect({ "z new", "first", "second", "z new", "second" })
    assert(feed()[1]:find("~") and feed()[1]:find("Deleted"))
    assert(feed()[2]:find("Modified"))
    return
  end
  if scenario == "advanced" then
    expect({ "second" })
    return
  end
  if scenario == "reverted" then
    expect({ "second", "second" })
    assert(feed()[1]:find("Reverted"))
    return
  end
  if scenario == "isolated" or scenario == "after_commit" then
    expect({ "Waiting for saved changes…" })
    return
  end
  if scenario == "commit_while_watching" then
    assert(vim.uv.fs_realpath(vim.env.REVIEW_WRITER) == state.root)
    expect({ "second", "second" })
    local function commit(path)
      local res = vim.system({ "git", "commit", "-qm", "update " .. path, "--", path }):wait()
      assert(res.code == 0, res.stderr)
    end
    assert(vim.fn.writefile({ "changed" }, "first") == 0)
    expect({ "first", "second", "second" })
    assert(vim.fn.writefile({ "changed" }, "second") == 0)
    expect({ "second", "first", "second", "second" })
    commit("first")
    expect({ "second" })
    commit("second")
    expect({ "Waiting for saved changes…" })
    assert(state.by_path.first and state.by_path.second, "configured branch comparison lost committed work")
    -- The configured base catches up without another change to HEAD.
    local advance = vim.system({ "git", "update-ref", "refs/heads/main", "HEAD" }):wait()
    assert(advance.code == 0, advance.stderr)
    assert(vim.wait(6000, function() return state.ancestor == state.head and #state.files == 0 end),
      "comparison still using the old target")
    return
  end
  error(scenario)
end

api.nvim_create_autocmd("VimEnter", {
  once = true, callback = function() api.nvim_exec_autocmds("UIEnter", {}) end,
})
vim.schedule(function()
  local ok, err = xpcall(check, debug.traceback)
  if not ok or vim.v.errmsg ~= "" then
    print("FAIL", scenario, err, vim.v.errmsg)
    vim.cmd("cquit 1")
  end
  print("PASS", scenario)
  vim.cmd("qa!")
end)
