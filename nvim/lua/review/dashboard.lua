-- Keep a separate pair of bottom splits and a code destination for each tab.
local api, state = vim.api, require("review")
local impact = require("review.impact")
local M, layouts = {}, {}

function M.current()
  return layouts[api.nvim_get_current_tabpage()]
end

local function code(win)
  if not win or not api.nvim_win_is_valid(win) or api.nvim_win_get_config(win).relative ~= "" then return false end
  local buf = api.nvim_win_get_buf(win)
  return buf == state.landing or (state.path(buf) and not vim.b[buf].review_base)
end

local function target(layout)
  if code(layout.target) then return layout.target end
  for _, win in ipairs(api.nvim_tabpage_list_wins(layout.tab)) do
    if code(win) then return win end
  end
end

-- Resolve the active buffer after window events settle. Watch scans also
-- invalidate the results when another file starts or stops referencing it.
function M.refresh(layout, force)
  local win = target(layout)
  if not win then return end
  local buf = api.nvim_win_get_buf(win)
  local active = api.nvim_get_current_win()
  if active == layout.impact.preview or (active == layout.impact.win and state.by_path[state.path(buf)]) then
    if force then layout.buf = nil end -- refresh after the user leaves the results
    return
  end
  if not force and layout.buf == buf then return end
  layout.target, layout.buf = win, buf
  impact.file(layout.impact, state, buf)
end

local function close(layout)
  if layouts[layout.tab] ~= layout then return end
  layouts[layout.tab] = nil
  if code(layout.target) then require("review.diff").promote(api.nvim_win_get_buf(layout.target)) end
  impact.invalidate(layout.impact)
  if layout.impact.preview and api.nvim_win_is_valid(layout.impact.preview) then
    api.nvim_win_close(layout.impact.preview, true)
  end
  layout.impact.close()
  layout.activity.close()
end

local function open()
  local tab = api.nvim_get_current_tabpage()
  local layout = { tab = tab, target = api.nvim_get_current_win() }
  layout.target = target(layout)
  if not layout.target then return end
  local function focus()
    local win = target(layout)
    if win then api.nvim_set_current_win(win) end
  end
  local bottom = { split = "below", win = -1, height = math.max(1, math.min(14, math.floor(vim.o.lines * 0.29))) }
  -- The separator uses one column. Match the existing sidebar on re-open.
  local left = require("review.explorer").width()
  layout.activity = require("review.activity").open(state, { split = bottom, focus = focus, width = left })
  local right = { split = "right", win = layout.activity.win, width = math.max(1, vim.o.columns - left - 1) }
  layout.impact = require("review.panel").open("Blast Radius", "review-file-impact", function(hit)
    local file = layout.impact.file
    if not file then return end
    local function jump(pos)
      if M.current() ~= layout or not target(layout) then return end
      focus()
      require("review.diff").location(hit.path, pos, file.revision)
    end
    if hit.path == file.path then return jump({ hit.line, hit.col }) end
    require("review.reference").open(layout.impact, hit, file.revision, jump)
  end, { split = right, focus = focus })
  vim.wo[layout.activity.win].winfixwidth = true
  layouts[tab] = layout
  api.nvim_create_autocmd("WinClosed", {
    pattern = { tostring(layout.activity.win), tostring(layout.impact.win) }, once = true,
    callback = vim.schedule_wrap(function() close(layout) end),
  })
  M.refresh(layout)
end

function M.toggle()
  local layout = M.current()
  if layout then
    local win = api.nvim_get_current_win()
    if win == layout.activity.win or win == layout.impact.win then
      local editor = target(layout)
      if editor then api.nvim_set_current_win(editor) end
    end
    return close(layout)
  end
  open()
  if M.current() then require("review.explorer").ensure() end
end

function M.preview(selection)
  local layout = M.current()
  if not layout then return end
  local tree = api.nvim_get_current_win()
  layout.pending = selection
  -- Coalesce moves in the same event loop turn without waiting for a pause.
  vim.schedule(function()
    if layout ~= M.current() or layout.pending ~= selection or api.nvim_get_current_win() ~= tree then return end
    local path, win = selection()
    if not path or not code(win) or state.path(api.nvim_win_get_buf(win)) == path then return end
    local file = state.by_path[path]
    local full = state.root .. "/" .. path
    local stat = vim.uv.fs_lstat(full)
    if not (file and (state.snapshot or file.status == "D" or file.mode == "120000")) then
      if not stat or stat.type ~= "file" or stat.size > 1024 * 1024 then return end
      local fd = vim.uv.fs_open(full, "r", 0)
      if not fd then return end
      local data = vim.uv.fs_read(fd, 4096, 0)
      vim.uv.fs_close(fd)
      if not data or data:find("\0", 1, true) then return end
    end
    layout.target = win
    -- Real files open synchronously in the editor. A snapshot can arrive
    -- later, after another selection or a change of focus in the tree.
    local function current()
      local active = api.nvim_get_current_win()
      return layout == M.current() and layout.pending == selection
        and (active == win or (active == tree and selection() == path))
    end
    impact.prepare(layout.impact, state, path)
    api.nvim_win_call(win, function()
      require("review.diff").open(file or { path = path }, false, nil, current)
    end)
    M.refresh(layout)
  end)
end

function M.setup()
  api.nvim_create_autocmd({ "WinEnter", "BufWinEnter", "BufEnter" }, {
    callback = function(ev)
      local layout = M.current()
      if not layout then return end
      local win = api.nvim_get_current_win()
      if code(win) then
        layout.target = win
        if ev.event == "WinEnter" then require("review.diff").promote(api.nvim_win_get_buf(win)) end
      end
      vim.schedule(function()
        if M.current() == layout and layout.impact.valid() then
          M.refresh(layout)
        end
      end)
    end,
  })
  if vim.g.review_dashboard ~= false then open() end
end

function M.changed()
  for _, layout in pairs(layouts) do
    impact.invalidate(layout.impact)
    if layout.impact.valid() then M.refresh(layout, true) end
  end
end

return M
