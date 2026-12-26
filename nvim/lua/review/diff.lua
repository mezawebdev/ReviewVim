-- Use CodeDiff's engine and inline renderer, not its tab/window manager.
-- A buffer may appear in several windows, including at different positions.
local api = vim.api
local git = require("codediff.core.git")
local inline = require("codediff.ui.inline")
local state = require("review")
local M = {}
local entries = {}
local refresh

local function revision(file, base, lines)
  local buf = api.nvim_create_buf(not base, true)
  local path = base and file.old_path or file.path
  local label = base and ("base-" .. buf) or (state.snapshot and "HEAD" or "deleted")
  vim.b[buf].review_path = path
  vim.b[buf].review_base = base
  vim.b[buf].snacks_main = not base
  vim.bo[buf].bufhidden = base and "wipe" or "hide"
  api.nvim_buf_set_name(buf, "review://" .. label .. "/" .. path)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = vim.filetype.match({ filename = path, buf = buf }) or ""
  require("review.audit").lock(buf)
  return buf
end

local function changes(before, after)
  -- The native engine returns no hunks if either input has zero lines.
  if #before == 0 or #after == 0 then
    if #before == #after then return { changes = {} } end
    return { changes = { {
      original = { start_line = 1, end_line = #before + 1 },
      modified = { start_line = 1, end_line = #after + 1 },
    } } }
  end
  return require("codediff.core.diff").compute_diff(before, after)
end

local function render(entry)
  if entry.rendered or not entry.result then return end
  inline.render_inline_diff(entry.buf, entry.result, entry.before, api.nvim_buf_get_lines(entry.buf, 0, -1, false))
  entry.rendered = true
  -- By default the first real line sits at the top of the viewport, hiding
  -- any deleted rows above it (notably for one-line and deleted files).
  local first = entry.result.changes[1]
  if first and first.modified.start_line == 1 and first.original.end_line > 1 then
    for _, win in ipairs(vim.fn.win_findbuf(entry.buf)) do
      if not vim.wo[win].diff and vim.w[win].review_source ~= entry.buf then
        api.nvim_win_call(win, function()
          if vim.fn.line("w0") == 1 then
            vim.fn.winrestview({ topfill = math.max(0, math.min(first.original.end_line, api.nvim_win_get_height(win)) - 1) })
          end
        end)
      end
    end
  end
end

-- Neovim 0.12 scopes a namespace to windows. An empty list means *all*
-- windows, so clear the marks when the only views left are plain/diff views.
local function visibility()
  local wins, visible, hidden = {}, {}, {}
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    local entry = entries[buf]
    if vim.wo[win].diff or vim.w[win].review_source == buf then
      if entry then hidden[entry] = true end
    else
      wins[#wins + 1] = win
      if entry then visible[entry] = true end
    end
  end
  api.nvim__ns_set(inline.ns_inline, { wins = next(hidden) and wins or {} })
  if #wins == 0 then
    for entry in pairs(hidden) do
      inline.clear(entry.buf)
      entry.rendered = false
    end
  end
  for entry in pairs(visible) do render(entry) end
end

local function read_blob(rev, path, done)
  git.get_file_content(rev, state.root, path, vim.schedule_wrap(function(err, lines)
    if err then return vim.notify(err, vim.log.levels.ERROR) end
    done(lines)
  end))
end

local function attach(buf)
  local file = state.by_path[state.path(buf)]
  if not file or vim.b[buf].review_base or entries[buf] then return end
  if state.snapshot and not vim.b[buf].review_path then return end
  local entry = { buf = buf, file = file }
  entries[buf] = entry
  local function compare(before)
    if entries[buf] ~= entry or not api.nvim_buf_is_loaded(buf) then return end
    local after = api.nvim_buf_get_lines(buf, 0, -1, false)
    if file.status == "D" or (#after == 1 and after[1] == "" and file.line_stats and file.line_stats.insertions == 0) then
      after = {}
    end
    entry.before = before
    entry.result = changes(before, after)
    if entry.on_ready then
      entry.on_ready()
      entry.on_ready = nil
    end
    -- Git may finish after BufWinEnter, including on the proposed side of
    -- an existing comparison. Resolve windows from their current buffers.
    vim.schedule(refresh)
  end
  if file.line_stats and file.line_stats.binary then
    vim.notify(file.path .. " • binary file")
  elseif file.status == "A" then
    compare({})
  else
    read_blob(state.ancestor, file.old_path or file.path, compare)
  end
end

local function jump(line)
  api.nvim_win_set_cursor(0, { math.min(line, api.nvim_buf_line_count(0)), 0 })
  vim.cmd.normal({ args = { "zvzz" }, bang = true })
end

function M.hunk(direction)
  local entry = entries[api.nvim_get_current_buf()]
  if not entry or not entry.result or vim.w.review_source == entry.buf then return false end
  local hunks = entry.result.changes
  local line = vim.fn.line(".")
  local target
  for _, hunk in ipairs(hunks) do
    local start = math.min(hunk.modified.start_line, vim.fn.line("$"))
    if direction == "first" or (direction == "next" and start > line) then
      target = start
      break
    elseif direction == "last" or (direction == "prev" and start < line) then
      target = start
    end
  end
  if target then
    vim.cmd.normal({ args = { "m'" }, bang = true })
    jump(target)
  end
  return true
end

-- Only an explicit side-by-side comparison adds a window. Let native diff
-- handle alignment and scroll binding. Never close a repurposed window.
local pairs_by_tab = {}
local function proposal_bar()
  return (state.snapshot and " HEAD" or " WORKTREE") .. "  %t"
end
local function restore(win)
  if vim.wo[win].diff then api.nvim_win_call(win, vim.cmd.diffoff) end
  vim.wo[win].winbar = ""
end

local function stop(tab)
  local pair = pairs_by_tab[tab]
  if not pair then return end
  pairs_by_tab[tab] = nil
  for _, win in ipairs({ pair.main, pair.left }) do
    if api.nvim_win_is_valid(win) then restore(win) end
  end
  if api.nvim_win_is_valid(pair.left) and api.nvim_win_get_buf(pair.left) == pair.base
    and api.nvim_win_is_valid(pair.main) then
    api.nvim_win_close(pair.left, true)
  end
  visibility()
end

local function beside(win, entry)
  local tab = api.nvim_win_get_tabpage(win)
  local pair = pairs_by_tab[tab]
  if pair and pair.main ~= win then return end
  local base = revision(entry.file, true, entry.before)
  if pair then
    pair.base = base
    api.nvim_win_set_buf(pair.left, base)
  else
    local left = api.nvim_open_win(base, false, { split = "left", win = win })
    pair = { main = win, left = left, base = base }
    pairs_by_tab[tab] = pair
  end
  pair.buf = entry.buf
  vim.w[win].review_source = nil
  for _, w in ipairs({ pair.left, win }) do
    api.nvim_win_call(w, function() vim.cmd.diffthis() end)
  end
  vim.wo[pair.left].winbar = " BASE · " .. state.ancestor:sub(1, 8) .. "  %t"
  vim.wo[win].winbar = proposal_bar()
  api.nvim_win_call(win, function()
    vim.cmd.diffupdate()
    vim.cmd.syncbind()
  end)
  visibility()
end

function M.layout()
  local tab = api.nvim_get_current_tabpage()
  if pairs_by_tab[tab] then return stop(tab) end
  local entry = entries[api.nvim_get_current_buf()]
  if entry and entry.result then beside(api.nvim_get_current_win(), entry) end
end

function M.open(file, side)
  if not file then return end
  local pair = pairs_by_tab[api.nvim_get_current_tabpage()]
  if pair and pair.left == api.nvim_get_current_win() then api.nvim_set_current_win(pair.main) end
  local win, origin = api.nvim_get_current_win(), api.nvim_get_current_buf()
  vim.w[win].review_request = file.path
  local function show(buf)
    local first_visit = not entries[buf]
    vim.bo[buf].buflisted = true
    vim.w[win].review_source = nil
    api.nvim_win_set_buf(win, buf)
    local entry = entries[buf]
    if not entry then return end
    local cursor = api.nvim_win_get_cursor(win)
    local function position()
      if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then return end
      if first_visit and entry.result.changes[1] and vim.deep_equal(cursor, api.nvim_win_get_cursor(win)) then
        api.nvim_win_call(win, function() jump(entry.result.changes[1].modified.start_line) end)
      end
      if side then beside(win, entry) end
    end
    if entry.result then position() else entry.on_ready = position end
  end
  if not state.snapshot and file.status ~= "D" and not (file.line_stats and file.line_stats.binary) then
    return show(vim.fn.bufadd(vim.fs.joinpath(state.root, file.path)))
  end
  local function snapshot(lines)
    -- Don't let a late blob read undo a subsequent picker selection or jump.
    if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= origin or vim.w[win].review_request ~= file.path then return end
    if not file.buf or not api.nvim_buf_is_loaded(file.buf) then file.buf = revision(file, false, lines) end
    show(file.buf)
  end
  if file.buf and api.nvim_buf_is_loaded(file.buf) then return show(file.buf) end
  if file.line_stats and file.line_stats.binary then return snapshot({ "Binary file: " .. file.path }) end
  if file.status == "D" then return snapshot({}) end
  read_blob(state.head, file.path, snapshot)
end

function M.navigate(direction)
  local files = state.files
  if #files == 0 then return end
  local file = state.by_path[state.path(0)]
  if direction == "first" then return M.open(files[1]) end
  if direction == "last" then return M.open(files[#files]) end
  local pending = state.by_path[vim.w.review_request]
  local index = pending and pending.index or file and file.index or (direction == 1 and 0 or 1)
  M.open(files[(index - 1 + direction * vim.v.count1) % #files + 1])
end

function M.source()
  local file = state.by_path[state.path(0)]
  if not file then return end
  if pairs_by_tab[api.nvim_get_current_tabpage()] then stop(api.nvim_get_current_tabpage()) end
  local buf = api.nvim_get_current_buf()
  if state.snapshot or file.status == "D" then
    if not vim.b.review_path then return M.open(file) end
    local path = vim.fs.joinpath(state.root, file.path)
    if vim.fn.filereadable(path) == 0 then return vim.notify("File absent from checkout") end
    local cursor = api.nvim_win_get_cursor(0)
    vim.cmd.edit(vim.fn.fnameescape(path))
    cursor[1] = math.min(cursor[1], api.nvim_buf_line_count(0))
    api.nvim_win_set_cursor(0, cursor)
    vim.notify("Working file • lines may differ from HEAD")
  else
    vim.w.review_source = vim.w.review_source ~= buf and buf or nil
    visibility()
  end
end

function M.context()
  if vim.wo.diff then return vim.cmd.normal({ args = { "zi" }, bang = true }) end
  local entry = entries[api.nvim_get_current_buf()]
  if not entry or not entry.result then return end
  if vim.wo.foldmethod == "manual" and vim.w.review_folds then
    vim.cmd.normal({ args = { "zE" }, bang = true })
    vim.wo.foldmethod, vim.wo.foldlevel = vim.w.review_folds.method, vim.w.review_folds.level
    vim.w.review_folds = nil
    return
  end
  vim.w.review_folds = { method = vim.wo.foldmethod, level = vim.wo.foldlevel }
  vim.wo.foldmethod, vim.wo.foldlevel = "manual", 0
  vim.cmd.normal({ args = { "zE" }, bang = true })
  local start = 1
  for _, hunk in ipairs(entry.result.changes) do
    local last = hunk.modified.start_line - 6
    if last > start then vim.cmd(start .. "," .. last .. "fold") end
    start = hunk.modified.end_line + 5
  end
  if start < vim.fn.line("$") then vim.cmd(start .. ",$fold") end
end

refresh = function()
  for tab, pair in pairs(pairs_by_tab) do
    if not api.nvim_win_is_valid(pair.left) or not api.nvim_win_is_valid(pair.main)
      or api.nvim_win_get_buf(pair.left) ~= pair.base then
      stop(tab)
    elseif api.nvim_win_get_buf(pair.main) ~= pair.buf then
      local entry = entries[api.nvim_win_get_buf(pair.main)]
      if not entry or (entry.file.line_stats and entry.file.line_stats.binary) then stop(tab)
      elseif entry.result then beside(pair.main, entry) end
    end
  end
  visibility()
end

function M.setup()
  api.nvim_create_autocmd("BufUnload", { callback = function(ev) entries[ev.buf] = nil end })
  api.nvim_create_autocmd("BufEnter", { callback = function() vim.w.review_request = nil end })
  -- Vim remembers window-local options for each previously shown buffer and
  -- copies them on split. Only the actual pair should have scroll binding.
  api.nvim_create_autocmd({ "BufWinEnter", "WinEnter" }, {
    callback = function()
      local pair = pairs_by_tab[api.nvim_get_current_tabpage()]
      local win = api.nvim_get_current_win()
      if vim.wo.winbar == proposal_bar() and (not pair or pair.main ~= win) then
        restore(win)
      end
    end,
  })
  api.nvim_create_autocmd({ "BufWinEnter", "BufReadPost" }, {
    callback = function(ev)
      if ev.event == "BufReadPost" then entries[ev.buf] = nil end
      attach(ev.buf)
    end,
  })
  api.nvim_create_autocmd({ "BufWinEnter", "WinNew", "WinClosed" }, { callback = vim.schedule_wrap(refresh) })
  api.nvim_create_autocmd("OptionSet", { pattern = "diff", callback = vim.schedule_wrap(visibility) })
  for _, win in ipairs(api.nvim_list_wins()) do attach(api.nvim_win_get_buf(win)) end
end

return M
