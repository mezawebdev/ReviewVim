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

local function activity(state, head, files, done)
  if head == state.ancestor then return done(nil, files, head, files) end
  vim.system({ "git", "diff", "--no-ext-diff", "--no-textconv", "--raw", "-z", "-M", head, "--" },
    { cwd = state.root }, vim.schedule_wrap(function(res)
      if res.code ~= 0 then return done(res.stderr) end
      local ok, edits = pcall(tracked, res.stdout)
      if not ok then return done(edits) end
      annotate(state, edits)
      for _, file in ipairs(files) do
        if file.status == "??" then edits[#edits + 1] = file end
      end
      done(nil, files, head, edits)
    end))
end

local function scan(state, done)
  local cmd = { "git", "diff", "--no-ext-diff", "--no-textconv", "--raw", "--numstat", "-z", "-M", state.ancestor }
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

-- Schedule the next scan only after the previous one completes. This bounds
-- work in large repos and avoids a recursive watcher for every directory.
function M.start(state, update)
  local stopped, last_error = false, nil
  local function tick()
    if stopped then return end
    local function finish(err, files, head, edits)
      if stopped then return end
      if not err or last_error ~= err then update(err, files, head, edits) end
      last_error = err
      if state.watch then vim.defer_fn(tick, 1500) end
    end
    if not state.watch then return scan(state, finish) end
    -- A commit can move HEAD without touching the files. Read it first so
    -- observations made before a commit never enter the next commit's feed.
    vim.system({ "git", "rev-parse", "--verify", "HEAD" }, { cwd = state.root }, vim.schedule_wrap(function(ref)
      if stopped then return end
      if ref.code ~= 0 then return finish(ref.stderr) end
      local head = vim.trim(ref.stdout)
      scan(state, function(err, files)
        if stopped then return end
        if err then return finish(err) end
        activity(state, head, files, finish)
      end)
    end))
  end
  vim.api.nvim_create_autocmd("VimLeavePre", { once = true, callback = function() stopped = true end })
  tick()
end

return M
