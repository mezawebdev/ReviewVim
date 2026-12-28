-- Use CodeDiff's engine and inline renderer, not its tab/window manager.
-- A buffer may appear in several windows, including at different positions.
local api = vim.api
local content = require("codediff.core.git.content")
local inline = require("codediff.ui.inline")
local state = require("review")
local M = {}
local entries = {}
local refresh

local function revision(file, base, lines, eol)
  local buf = api.nvim_create_buf(not base, true)
  local path = base and file.old_path or file.path
  local label = base and ("base-" .. buf) or (state.snapshot and "HEAD" or "worktree-" .. buf)
  vim.b[buf].review_path = path
  vim.b[buf].review_base = base
  vim.b[buf].snacks_main = not base
  vim.bo[buf].bufhidden = base and "wipe" or "hide"
  api.nvim_buf_set_name(buf, "review://" .. label .. "/" .. path)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].endofline = eol == true
  if not file.missing and (base and file.old_mode or file.mode) ~= "120000" then
    vim.bo[buf].filetype = vim.filetype.match({ filename = path, buf = buf }) or ""
  end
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
  if entry.note then
    api.nvim_buf_set_extmark(entry.buf, inline.ns_inline, 0, 0, {
      virt_text = { { "  " .. entry.note, "DiagnosticInfo" } }, virt_text_pos = "eol",
    })
  end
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

-- CodeDiff's line cache discards the final newline. Keep that bit alongside
-- the lines so a newline-only change remains visible in both layouts.
function M.read_blob(rev, path, done, failed)
  vim.system({ "git", "cat-file", "blob", rev .. ":" .. path }, { cwd = state.root },
    vim.schedule_wrap(function(res)
      if res.code ~= 0 then
        if failed then return failed(res.stderr) end
        return vim.notify(res.stderr, vim.log.levels.ERROR)
      end
      local data = content.decode_content(res.stdout, vim.o.fileencodings):gsub("\r\n", "\n")
      local lines = vim.split(data, "\n", { plain = true })
      if lines[#lines] == "" then table.remove(lines) end
      done(lines, data:sub(-1) == "\n")
    end))
end

local function metadata(file, before_eol, after_eol)
  local notes = {}
  if file.mode == "120000" then notes[#notes + 1] = "Symlink target" end
  if file.old_mode and file.old_mode ~= file.mode and file.old_mode ~= "000000" and file.mode ~= "000000" then
    notes[#notes + 1] = "Mode " .. file.old_mode .. " → " .. file.mode
  end
  if before_eol ~= nil and before_eol ~= after_eol and file.status ~= "D"
    and file.old_mode ~= "120000" and file.mode ~= "120000" then
    notes[#notes + 1] = after_eol and "Final newline added" or "Final newline removed"
  end
  if #notes > 0 then return table.concat(notes, " · ") end
end

local function virtual(file)
  return state.snapshot or file.status == "D" or file.mode == "120000" or file.mode == "160000"
    or (file.line_stats and file.line_stats.binary) or false
end

local function attach(buf)
  local file = state.by_path[state.path(buf)]
  if not file or vim.b[buf].review_base or entries[buf] then return end
  if virtual(file) and file.buf ~= buf then return end
  local entry = { buf = buf, file = file }
  entries[buf] = entry
  local function compare(before, eol)
    if entries[buf] ~= entry or not api.nvim_buf_is_loaded(buf) then return end
    local after = api.nvim_buf_get_lines(buf, 0, -1, false)
    if file.status == "D" or (#after == 1 and after[1] == "" and file.line_stats and file.line_stats.insertions == 0) then
      after = {}
    end
    entry.before, entry.eol = before, eol
    entry.note = metadata(file, eol, vim.bo[buf].endofline)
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
  elseif file.status == "A" or file.status == "??" or file.old_mode == "160000" then
    compare({})
  else
    M.read_blob(state.ancestor, file.old_path or file.path, compare)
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
local function proposal_bar(note)
  return (state.snapshot and " HEAD" or " WORKTREE") .. "  %t" .. (note and " · " .. note or "")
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
  local base = revision(entry.file, true, entry.before, entry.eol)
  if pair then
    pair.base = base
    api.nvim_win_set_buf(pair.left, base)
  else
    local left = api.nvim_open_win(base, false, { split = "left", win = win })
    pair = { main = win, left = left, base = base }
    pairs_by_tab[tab] = pair
  end
  pair.buf, pair.entry = entry.buf, entry
  vim.w[win].review_source = nil
  for _, w in ipairs({ pair.left, win }) do
    api.nvim_win_call(w, function() vim.cmd.diffthis() end)
  end
  vim.wo[pair.left].winbar = " BASE · " .. state.ancestor:sub(1, 8) .. "  %t"
  vim.wo[win].winbar = proposal_bar(entry.note)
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

local function locate(win, pos)
  local buf = api.nvim_win_get_buf(win)
  local line = math.min(pos[1], api.nvim_buf_line_count(buf))
  api.nvim_win_set_cursor(win, { line, pos[2] })
  api.nvim_win_call(win, function() vim.cmd("normal! zvzz") end)
end

-- Keep only the current passive preview. Entering the editor promotes it
-- to an ordinary listed buffer, preserving already-open buffers throughout.
function M.promote(buf)
  if not vim.b[buf].review_preview then return end
  vim.b[buf].review_preview = nil
  vim.bo[buf].bufhidden = vim.b[buf].review_path and "hide" or ""
  vim.bo[buf].buflisted = true
end

function M.open(file, side, pos, preview)
  if not file then return end
  local pair = pairs_by_tab[api.nvim_get_current_tabpage()]
  if pair and pair.left == api.nvim_get_current_win() then api.nvim_set_current_win(pair.main) end
  local win, origin = api.nvim_get_current_win(), api.nvim_get_current_buf()
  vim.w[win].review_request = file.path
  local function show(buf)
    local first_visit = not entries[buf]
    if preview and not vim.bo[buf].buflisted and (not api.nvim_buf_is_loaded(buf) or vim.b[buf].review_path) then
      vim.b[buf].review_preview = true
      vim.bo[buf].bufhidden = "wipe"
    elseif not preview then
      M.promote(buf)
      vim.bo[buf].buflisted = true
    end
    vim.w[win].review_source = nil
    api.nvim_win_set_buf(win, buf)
    if pos then locate(win, pos) end
    local entry = entries[buf]
    if not entry then return end
    local cursor = api.nvim_win_get_cursor(win)
    local function position()
      if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then return end
      if not pos and first_visit and entry.result.changes[1] and vim.deep_equal(cursor, api.nvim_win_get_cursor(win)) then
        api.nvim_win_call(win, function() jump(entry.result.changes[1].modified.start_line) end)
      end
      if side then beside(win, entry) end
    end
    if entry.result then position() else entry.on_ready = position end
  end
  if not virtual(file) or (preview and not state.by_path[file.path]) then
    local stat = vim.uv.fs_lstat(state.root .. "/" .. file.path)
    if not stat or stat.type ~= "file" then return vim.notify("File changed on disk. Refreshing review…") end
    return show(vim.fn.bufadd(vim.fs.joinpath(state.root, file.path)))
  end
  local function snapshot(lines, eol)
    -- Don't let a late blob read undo a subsequent picker selection or jump.
    if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= origin or vim.w[win].review_request ~= file.path then return end
    if state.by_path[file.path] ~= file or (preview and not preview()) then return end
    if not file.buf or not api.nvim_buf_is_loaded(file.buf) then
      file.buf = revision(file, false, lines, eol)
      if preview then vim.bo[file.buf].buflisted = false end
    end
    show(file.buf)
  end
  if file.buf and api.nvim_buf_is_loaded(file.buf) then return show(file.buf) end
  if file.line_stats and file.line_stats.binary then return snapshot({ "Binary file: " .. file.path }) end
  if file.status == "D" then return snapshot({}) end
  if file.mode == "160000" then return snapshot({ "Submodule: " .. file.path }) end
  if not state.snapshot and file.mode == "120000" then
    if not file.link then return vim.notify("Cannot read link target") end
    return snapshot(vim.split(file.link, "\n", { plain = true }), false)
  end
  M.read_blob(state.head, file.path, snapshot)
end

-- An impact result may belong to an unchanged file in a pinned revision.
-- Read that revision as well, even if a different file now exists on disk.
function M.location(path, pos, rev)
  local win, origin = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local file = state.by_path[path]
  vim.cmd("normal! m'")
  if file and (rev == state.head or (not rev and not state.snapshot)) then return M.open(file, false, pos) end
  if rev then
    local base = rev == state.ancestor
    local name = "review://HEAD/" .. path
    if not base then
      for _, buf in ipairs(api.nvim_list_bufs()) do
        if api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_name(buf) == name then
          api.nvim_win_set_buf(win, buf)
          return locate(win, pos)
        end
      end
    end
    vim.w[win].review_request = path
    return M.read_blob(rev, path, function(lines, eol)
      if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= origin
        or vim.w[win].review_request ~= path then return end
      api.nvim_win_set_buf(win, revision({ path = path }, base, lines, eol))
      locate(win, pos)
    end)
  end
  local full = state.root .. "/" .. path
  local stat = vim.uv.fs_lstat(full)
  if not stat or stat.type ~= "file" then return vim.notify("File no longer available: " .. path) end
  vim.cmd.edit(vim.fn.fnameescape(full))
  if pos then locate(win, pos) end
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
    local stat = vim.uv.fs_lstat(path)
    if stat and stat.type == "link" then return vim.notify("Symlink target · " .. (vim.uv.fs_readlink(path) or "?")) end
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
    elseif api.nvim_win_get_buf(pair.main) ~= pair.buf or pair.entry ~= entries[pair.buf] then
      local entry = entries[api.nvim_win_get_buf(pair.main)]
      if not entry or (entry.file.line_stats and entry.file.line_stats.binary) then stop(tab)
      elseif entry.result then beside(pair.main, entry) end
    end
  end
  visibility()
end

function M.checktime()
  -- Also catches missed filesystem events and atomic replacements.
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    if require("review.audit").workspace_file(buf) then
      local stat = vim.uv.fs_lstat(api.nvim_buf_get_name(buf))
      if stat and stat.type == "file" then vim.cmd("silent! checktime " .. buf) end
    end
  end
end

function M.update()
  for buf, entry in pairs(entries) do
    if state.by_path[entry.file.path] ~= entry.file then
      entries[buf] = nil
      inline.clear(buf)
      if vim.b[buf].review_path then
        vim.bo[buf].buflisted = false
        vim.bo[buf].bufhidden = "wipe"
      end
    end
  end
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    local current = state.path(buf)
    local file = state.by_path[current]
    local path = vim.b[buf].review_path
    if not file and current and not vim.b[buf].review_base then
      local full = state.root .. "/" .. current
      local stat, _, err = vim.uv.fs_lstat(full)
      if path and stat and stat.type == "file" then
        -- A restored file can disappear from the change list altogether.
        local restored = vim.fn.bufadd(full)
        vim.bo[restored].buflisted = true
        api.nvim_win_set_buf(win, restored)
        vim.cmd("silent! checktime " .. restored)
      elseif err == "ENOENT" and not vim.b[buf].review_missing and not vim.bo[buf].modified then
        -- A deletion and its commit can both land between scans. Never
        -- leave the old text on screen as if it were the clean checkout.
        local absent = revision({ path = current, missing = true }, false, { "File absent from checkout: " .. current })
        vim.b[absent].review_missing = true
        vim.bo[absent].bufhidden = "wipe"
        api.nvim_win_set_buf(win, absent)
      end
    elseif file and not vim.b[buf].review_base and (virtual(file) ~= (path ~= nil)
      or (path and file.buf ~= buf)) then
      api.nvim_win_call(win, function() M.open(file) end)
    elseif not vim.b[buf].review_path then
      attach(buf)
    end
  end
  refresh()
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
      if vim.startswith(vim.wo.winbar, proposal_bar()) and (not pair or pair.main ~= win) then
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
