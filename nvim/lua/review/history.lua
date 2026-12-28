-- Only local observations for the current HEAD are saved outside the checkout.
local uv = vim.uv
local M = { limit = 100 }
-- Earlier caches mixed events from multiple commits without per-event IDs.
local version = 2

function M.path(state)
  local scope = table.concat({ state.root, state.branch, state.base, state.untracked and "watch" or "tracked" }, "\n")
  return vim.fn.stdpath("state") .. "/activity/" .. vim.fn.sha256(scope) .. ".mpack"
end

local function valid_path(path)
  return type(path) == "string" and path ~= "" and not path:find("^/") and not path:find("%z")
    and not ("/" .. path .. "/"):find("/../", 1, true)
end

function M.load(path, colors)
  local fd = uv.fs_open(path, "r", 0)
  if not fd then return {} end
  local data = uv.fs_read(fd, 1024 * 1024, 0)
  uv.fs_close(fd)
  local ok, cache = pcall(vim.mpack.decode, data)
  if not ok or type(cache) ~= "table" or cache.version ~= version or type(cache.head) ~= "string"
    or type(cache.events) ~= "table" or not vim.islist(cache.events) or #cache.events > M.limit then return {} end
  for _, event in ipairs(cache.events) do
    if type(event) ~= "table" or not colors[event.kind] or not valid_path(event.path)
      or (event.from and not valid_path(event.from)) or type(event.time) ~= "number"
      or type(event.nsec) ~= "number" then return {} end
    event.hl = colors[event.kind]
  end
  return cache.events, cache.head
end

-- A killed process must not leave half a history file for the next session.
function M.save(path, head, events)
  local records = {}
  for _, e in ipairs(events) do
    records[#records + 1] = { path = e.path, kind = e.kind, from = e.from, time = e.time, nsec = e.nsec,
      stamp = e.stamp, estimated = e.estimated }
  end
  local data = vim.mpack.encode({ version = version, head = head, events = records })
  vim.fn.mkdir(vim.fs.dirname(path), "p", 448)
  local fd, temp = uv.fs_mkstemp(path .. ".XXXXXX")
  if not fd then return false end
  local written = uv.fs_write(fd, data, 0)
  uv.fs_close(fd)
  if written == #data and uv.fs_rename(temp, path) then return true end
  uv.fs_unlink(temp)
  return false
end

-- The format emits a commit timestamp and then NUL-delimited status/path
-- records. Consume paths positionally so even numeric filenames are safe.
function M.latest(state, done)
  if state.head == state.ancestor then return end
  local paths = state.by_path
  vim.system({ "git", "log", "--format=%ct", "--no-show-signature", "--no-notes", "--no-decorate",
    "--no-color", "--no-ext-diff", "--no-textconv", "--name-status", "-z", "-M", "-1",
    "--diff-merges=first-parent", state.head, "--" }, { cwd = state.root }, vim.schedule_wrap(function(res)
    if res.code ~= 0 then return vim.notify("Cannot read review history: " .. res.stderr, vim.log.levels.WARN) end
    local events, time = {}, nil
    local next_field = res.stdout:gmatch("[^%z]+")
    for field in next_field do
      if tonumber(field) then
        time = tonumber(field)
      else
        local status, path, from = field:match("%u"), next_field(), nil
        if status == "R" or status == "C" then from, path = path, next_field() end
        if time and paths[path] then
          events[#events + 1] = { time = time, nsec = 0, status = status, path = path, from = from }
          if #events == M.limit then break end
        end
      end
    end
    done(events)
  end))
end

return M
