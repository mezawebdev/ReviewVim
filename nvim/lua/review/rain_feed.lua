-- Only the open animation holds source text. The watcher's file identities
-- tell us when to compare two saves, independently of the cumulative diff.
local uv = vim.uv
local M = {}
local max_bytes, max_files = 128 * 1024, 64

local function read(root, path)
  local full = root .. "/" .. path
  local stat, _, err = uv.fs_lstat(full)
  if not stat then return err == "ENOENT" and "" or nil end
  if stat.type ~= "file" or stat.size > max_bytes or uv.fs_realpath(full) ~= full then return end
  local fd = uv.fs_open(full, "r", 0)
  if not fd then return end
  local text = uv.fs_read(fd, stat.size, 0)
  uv.fs_close(fd)
  if text and not text:find("\0", 1, true) then return text end
end

local function changes(path, before, after, emit)
  if not before or not after or before == after or before:find("\0", 1, true) then return end
  local hunks = vim.text.diff(before, after, { result_type = "indices", algorithm = "histogram" })
  local old, new = vim.split(before, "\n", { plain = true }), vim.split(after, "\n", { plain = true })
  for i = 1, math.min(#hunks, 4) do
    local a, removed, b, added = unpack(hunks[i])
    local lines = {}
    local function take(source, start, count, sign, limit)
      for n = start, start + math.min(count, limit) - 1 do
        lines[#lines + 1] = { sign, source[n] }
      end
    end
    take(old, a, removed, "-", added > 0 and 2 or 5)
    take(new, b, added, "+", 6 - #lines)
    emit(path, added > 0 and b or a, lines, added > 0 and after or before)
  end
end

function M.start(state, sample, emit, ripple)
  local jobs, saved, recent = {}, {}, {}
  local stopped = false
  -- Bound both the background sample and the initial Git version of a
  -- previously clean file. Never wait for Git in the animation loop.
  local function git(args, done)
    local chunks, bytes, job = {}, 0, nil
    job = vim.system(args, {
      cwd = state.root, timeout = 5000,
      stdout = function(_, chunk)
        if not chunk or bytes > max_bytes then return end
        bytes = bytes + #chunk
        if bytes > max_bytes then
          chunks[#chunks + 1] = chunk:sub(1, #chunk + max_bytes - bytes)
          return job:kill(15)
        end
        chunks[#chunks + 1] = chunk
      end,
    }, vim.schedule_wrap(function(result)
      jobs[job] = nil
      if not stopped then done(table.concat(chunks), result.code == 0 and bytes <= max_bytes) end
    end))
    jobs[job] = true
  end

  local function source(hit, done)
    if hit.text then return done(hit.text) end
    if not hit.revision then return done(read(state.root, hit.path)) end
    git({ "git", "cat-file", "blob", hit.revision .. ":" .. hit.path }, function(text, ok)
      done(ok and not text:find("\0", 1, true) and text or nil)
    end)
  end
  local atlas = require("review.rain_insights").start(state, git, source)
  atlas.read = function(hit, show, failed)
    source(hit, function(text)
      if not text or text == "" then return failed("No preview available for " .. hit.path) end
      show(vim.split(text, "\n", { plain = true }))
    end)
  end

  local function scan(files, by_path, initial)
    -- A checkout or commit establishes a new baseline, not a batch of saves.
    if initial then saved, recent = {}, {} end
    local previous = state.by_path
    local function update(path, file)
      local prior = previous[path]
      local before = saved[path]
      local after = read(state.root, path)
      if before then table.remove(recent, vim.fn.index(recent, path) + 1) end
      saved[path] = file and after or nil
      if saved[path] then
        recent[#recent + 1] = path
        if #recent > max_files then saved[table.remove(recent, 1)] = nil end
      end
      if initial then
        if after then sample(after:sub(1, 2048)) end
      elseif prior then
        changes(path, before, after, emit)
      elseif file.status == "A" or file.status == "??" or file.status == "C" then
        changes(path, "", after, emit)
      elseif after and vim.tbl_count(jobs) < 8 then
        local head = state.head
        git({ "git", "cat-file", "blob", state.ancestor .. ":" .. (file.old_path or path) }, function(base, ok)
          if ok and head == state.head then changes(path, base, after, emit) end
        end)
      end
    end
    -- A path leaving the diff can be a deletion or a restored file.
    if not initial then
      for path in pairs(saved) do
        if not by_path[path] then update(path) end
      end
    end
    -- Limit work per scan, not per session. A busy branch must still leave
    -- room for the next new file even when the cache is full.
    local count = 0
    for _, file in ipairs(files) do
      if initial or previous[file.path] ~= file then
        update(file.path, file)
        count = count + 1
        if count == max_files then break end
      end
    end
  end

  if state.watch then
    scan(state.files, state.by_path, true)
    state.on_scan = scan
    state.on_head = function(head)
      atlas.refresh(head)
      ripple(head)
    end
  end
  atlas.stop = function()
    stopped = true
    state.on_scan, state.on_head = nil, nil
    for job in pairs(jobs) do
      if not job:is_closing() then job:kill(15) end
    end
  end
  return atlas
end

return M
