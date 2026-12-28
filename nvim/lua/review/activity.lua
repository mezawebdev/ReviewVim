local M = {}
local store = require("review.history")
local history, panels = {}, {}
local previous, head, cache = {}, nil, nil
local branch, base
local colors = {
  Added = "Added", Modified = "Changed", Deleted = "Removed", Renamed = "Special", Reverted = "Comment",
}

local function age(seconds)
  if seconds < 2 then return "now" end
  if seconds < 60 then return seconds .. "s ago" end
  if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
  if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
  return math.floor(seconds / 86400) .. "d ago"
end

-- Keep the filename visible before spending space on the age or old path.
local function format(event, now, width)
  local path = (event.from and event.from .. " → " or "") .. event.path
  local time = (event.estimated and "~" or "") .. age(now - event.time)
  local label = ("  %-9s %-10s"):format(time, event.kind)
  if #label + vim.fn.strdisplaywidth(path) > width then
    path = event.path
    label = time:gsub(" ago", "") .. " " .. event.kind .. " "
    if #label + vim.fn.strdisplaywidth(path) > width then
      local code = event.kind == "Reverted" and "U" or event.kind:sub(1, 1)
      label = time:gsub(" ago", "") .. " " .. code .. " "
      if #label + vim.fn.strdisplaywidth(path) > width then path = vim.fs.basename(path) end
      if #label + vim.fn.strdisplaywidth(path) > width then label = code .. " " end
    end
  end
  event.text, event.prefix = label .. path, #label
end

local function redraw(state, opening, initial_width)
  if not next(panels) then return end
  local now = os.time()
  for _, panel in pairs(panels) do
    if panel.valid() then
      local width = panel == opening and initial_width or vim.api.nvim_win_get_width(panel.win)
      if #history == 0 then
        local message = not state.head and "Waiting for the first commit."
          or state.watch and "Waiting for saved changes…"
          or "No changes in the latest commit."
        if width < 30 then message = state.watch and "Waiting…" or "No activity." end
        panel.draw({ { text = "  " .. message, hl = "Comment" } })
      else
        for _, event in ipairs(history) do format(event, now, width) end
        panel.draw(vim.list_extend({}, history))
      end
    end
  end
end

local function newest(events)
  -- Keep the original order for ties.
  for i, event in ipairs(events) do event.order = i end
  table.sort(events, function(a, b)
    if a.time ~= b.time then return a.time > b.time end
    if a.nsec ~= b.nsec then return a.nsec > b.nsec end
    return a.order < b.order
  end)
  for i = #events, store.limit + 1, -1 do events[i] = nil end
  return events
end

local function persist()
  if not cache then return end
  local ok, saved = pcall(store.save, cache, head, history)
  if not ok or not saved then
    cache = nil
    vim.notify("Could not save Recent Activity. Keeping it in memory.", vim.log.levels.WARN)
  end
end

local kinds = { A = "Added", ["??"] = "Added", D = "Deleted", R = "Renamed", C = "Added" }

local function stamp(file)
  return table.concat({ file.stamp or "-", file.mode or "-", file.old_path or "" }, ":")
end

local function record(events, kind, path, time, initial)
  local event = { path = path, kind = kind, hl = colors[kind] }
  if time then
    event.time, event.nsec = time.sec, time.nsec
  else
    local sec, usec = vim.uv.gettimeofday()
    event.time, event.nsec = sec, usec * 1000
    event.estimated = initial
  end
  events[#events + 1] = event
  return event
end

-- Compare against the last local diff, independently of the review range.
-- Reset before recording edits so a commit never looks like a mass revert.
function M.update(state, tip, edits)
  local initial = branch ~= state.branch or base ~= state.base
  if initial then
    branch, base = state.branch, state.base
    previous = {}
    cache = store.path(state)
    history, head = store.load(cache, colors)
    if head == tip then
      for i = #history, 1, -1 do
        local event = history[i]
        previous[event.path] = event.stamp
      end
    end
  end
  local reset = head ~= tip
  if reset then history, previous, head = {}, {}, tip end

  local events, current, moved = {}, {}, {}
  for _, file in ipairs(edits) do
    local path = file.path
    current[path] = stamp(file)
    if file.status == "R" then moved[file.old_path] = true end
    if previous[path] ~= current[path] then
      local kind = kinds[file.status] or "Modified"
      if previous[path] and kind ~= "Deleted" then kind = "Modified" end
      local event = record(events, kind, path, file.mtime, initial)
      event.stamp = current[path]
      if kind == "Renamed" then event.from = file.old_path end
    end
  end
  for path in pairs(previous) do
    if not current[path] and not moved[path] then
      local stat = vim.uv.fs_lstat(state.root .. "/" .. path)
      record(events, stat and "Reverted" or "Deleted", path, stat and stat.mtime, initial)
    end
  end
  previous = current
  if #events > 0 then history = newest(vim.list_extend(events, history)) end
  if #events > 0 or reset then persist() end
  redraw(state)
end

function M.latest(state)
  store.latest(state, function(events)
    for _, event in ipairs(events) do
      event.kind = kinds[event.status] or "Modified"
      event.hl = colors[event.kind]
    end
    history = events
    redraw(state)
  end)
end

function M.open(state, dock)
  if not dock then
    local layout = require("review.dashboard").current()
    if layout then return vim.api.nvim_set_current_win(layout.activity.win) end
  end
  local title = dock and dock.width < 16 and "Activity" or "Recent activity"
  local panel = require("review.panel").open(title, "review-activity", function(event)
    if dock then dock.focus() else require("review.explorer").focus_code() end
    require("review.diff").location(event.path, nil, state.snapshot and state.head or nil)
  end, dock)
  panels[panel.buf] = panel
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = panel.buf, once = true, callback = function() panels[panel.buf] = nil end,
  })
  redraw(state, panel, dock and dock.width)
  return panel
end

return M
