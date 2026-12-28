-- One Git comparison supplies paths, modes and counts from the same scan.
-- NUL delimiters preserve tabs, non-ASCII names and both sides of a rename.
local M = {}

local function tracked(raw)
  local fields = vim.split(raw, "\0", { plain = true })
  local files, paths, i = {}, {}, 1
  while fields[i]:sub(1, 1) == ":" do
    local old, new, status = fields[i]:match("^:(%d+) (%d+) %x+ %x+ (%u)")
    assert(status, "unexpected Git raw diff record")
    local file = { status = status, old_mode = old, mode = new, path = fields[i + 1] }
    i = i + 2
    if status == "R" or status == "C" then
      file.old_path, file.path = file.path, fields[i]
      i = i + 1
    end
    files[#files + 1], paths[file.path] = file, file
  end
  while i < #fields do
    local added, deleted, path = fields[i]:match("^([^\t]+)\t([^\t]+)\t(.*)$")
    if path == "" then
      path = fields[i + 2]
      i = i + 2
    end
    if paths[path] then
      paths[path].line_stats = { insertions = tonumber(added) or 0, deletions = tonumber(deleted) or 0, binary = added == "-" }
    end
    i = i + 1
  end
  return files, paths
end

local function fingerprint(stat)
  if stat then return table.concat({ stat.ino, stat.size, stat.mtime.sec, stat.mtime.nsec }, ":"), stat.mtime end
end

local function new_file(path, full, stat, previous)
  local stamp = fingerprint(stat)
  if previous and previous.status == "??" and previous.stamp == stamp then return previous end
  local file = { path = path, status = "??", stamp = stamp, mtime = stat.mtime }
  if stat.type == "link" then
    file.mode, file.link = "120000", vim.uv.fs_readlink(full)
  elseif stat.size <= 1024 * 1024 then
    local fd = vim.uv.fs_open(full, "r", 0)
    if fd then
      local data = vim.uv.fs_read(fd, stat.size, 0) or ""
      vim.uv.fs_close(fd)
      local _, n = data:gsub("\n", "")
      file.line_stats = { insertions = n + (#data > 0 and data:sub(-1) ~= "\n" and 1 or 0),
        deletions = 0, binary = data:find("\0", 1, true) ~= nil }
    end
  end
  return file
end

-- Yield between batches so a large generated directory cannot monopolize
-- the editor. Unchanged untracked files reuse their cached counts.
local function append_new(state, raw, files, paths, done)
  local next_path = raw:gmatch("[^%z]+")
  local function batch()
    local start = vim.uv.hrtime()
    repeat
      local path = next_path()
      if not path then return done(nil, files) end
      local full = state.root .. "/" .. path
      local stat = not paths[path] and vim.uv.fs_lstat(full)
      if stat and (stat.type == "file" or stat.type == "link") then
        files[#files + 1] = new_file(path, full, stat, state.by_path[path])
      end
    until vim.uv.hrtime() - start > 4000000
    vim.schedule(batch)
  end
  batch()
end

local function annotate(state, files)
  for _, file in ipairs(files) do
    local full = state.root .. "/" .. file.path
    if file.mode == "120000" then file.link = vim.uv.fs_readlink(full) end
    -- Same-size replacements can have exactly the same Git line counts.
    if file.status ~= "D" then file.stamp, file.mtime = fingerprint(vim.uv.fs_lstat(full)) end
  end
end

local function activity(state, range, files, done)
  local head = range.head
  if head == range.ancestor then return done(nil, files, range, files) end
  vim.system({ "git", "diff", "--no-ext-diff", "--no-textconv", "--raw", "-z", "-M", head, "--" },
    { cwd = state.root }, vim.schedule_wrap(function(res)
      if res.code ~= 0 then return done(res.stderr) end
      local ok, edits = pcall(tracked, res.stdout)
      if not ok then return done(edits) end
      annotate(state, edits)
      for _, file in ipairs(files) do
        if file.status == "??" then edits[#edits + 1] = file end
      end
      done(nil, files, range, edits)
    end))
end

local function scan(state, range, done)
  local cmd = { "git", "diff", "--no-ext-diff", "--no-textconv", "--raw", "--numstat", "-z", "-M", range.ancestor }
  if state.snapshot then cmd[#cmd + 1] = state.head end
  cmd[#cmd + 1] = "--"
  vim.system(cmd, { cwd = state.root }, vim.schedule_wrap(function(res)
    if res.code ~= 0 then return done(res.stderr) end
    local ok, files, paths = pcall(tracked, res.stdout)
    if not ok then return done(files) end
    if not state.snapshot then annotate(state, files) end
    if not state.untracked then return done(nil, files) end
    vim.system({ "git", "ls-files", "--others", "--exclude-standard", "-z" }, { cwd = state.root },
      vim.schedule_wrap(function(other)
        if other.code ~= 0 then return done(other.stderr) end
        append_new(state, other.stdout, files, paths, done)
      end))
  end))
end

-- The worktree's HEAD reflog normally changes on a commit, even when
-- the file and index timestamps don't. Poll as well for edits, disabled
-- reflogs and missed events. Never run two comparisons concurrently.
function M.start(state, update)
  if not state.watch then return scan(state, state, update) end
  local stopped, busy, head_changed, file_changed = false, false, false, false
  local last_error
  local timer, watches = vim.uv.new_timer(), {}
  local tick
  local function schedule(ms)
    if stopped then return end
    timer:start(ms, 0, vim.schedule_wrap(tick))
  end
  tick = function()
    if stopped then return end
    if busy then file_changed = true return end
    busy, file_changed = true, false
    local function finish(err, files, range, edits)
      if stopped then return end
      busy = false
      -- A ref moved mid-scan. Don't publish results for the previous tip.
      if head_changed then
        head_changed = false
        return schedule(50)
      end
      schedule(file_changed and 50 or 1500)
      if not err or last_error ~= err then update(err, files, range, edits) end
      last_error = err
    end
    vim.system({ "git", "rev-parse", "HEAD", "--symbolic-full-name", "HEAD" }, { cwd = state.root },
      vim.schedule_wrap(function(ref)
        if stopped then return end
        if ref.code ~= 0 then
          if not state.head then return finish(nil, {}) end
          return finish(ref.stderr)
        end
        local head, name = ref.stdout:match("^(%x+)\n([^\n]+)")
        if not head then return finish("Cannot resolve HEAD") end
        local branch = name:match("^refs/heads/(.+)")
        require("review.git").range(state, head, branch, function(err, range)
          if stopped then return end
          if err then return finish(err) end
          scan(state, range, function(scan_err, files)
            if stopped then return end
            if scan_err then return finish(scan_err) end
            activity(state, range, files, finish)
          end)
        end)
      end))
  end
  -- The existing buffer watchers also catch file replacements. Finish
  -- in-flight work on a busy checkout so continuous saves cannot starve it.
  state.request_scan = function()
    if busy then file_changed = true else schedule(10) end
  end
  local function watch(dir)
    if stopped or watches[dir] then return end
    local handle = vim.uv.new_fs_event()
    if not handle then return end
    local ok = handle:start(dir, {}, function(err, path)
      if err or stopped then return end
      -- The logs directory may first appear on the initial commit.
      if dir == state.git_dir and path == "logs" then
        watch(dir .. "/logs")
      elseif dir == state.git_dir and path == "index" then
        -- Staging can change the path list without touching a working file.
        return state.request_scan()
      elseif path ~= "HEAD" then return end
      if busy then head_changed = true else schedule(80) end
    end)
    if ok then watches[dir] = handle else handle:close() end
  end
  if state.git_dir then
    watch(state.git_dir)
    watch(state.git_dir .. "/logs")
  end
  vim.api.nvim_create_autocmd("VimLeavePre", { once = true, callback = function()
    stopped = true
    state.request_scan = nil
    timer:close()
    for _, handle in pairs(watches) do handle:close() end
  end })
  tick()
end

return M
