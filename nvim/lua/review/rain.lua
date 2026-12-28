-- A transient, full-editor canvas. Virtual text leaves the review buffers,
-- their cursors, and the undo and jump lists alone.
local api = vim.api
local ns = api.nvim_create_namespace("review.rain")
local M, active = {}, nil
local random, floor = math.random, math.floor
local cards = require("review.rain_cards")
local idle_speed, live_speed = 0.415, 0.965
local function now() return vim.uv.hrtime() / 1e9 end

local accents = { "Function", "Keyword", "Type" }
local function palette()
  local color = Snacks.util.color
  -- Keep the canvas transparent when Normal is transparent. Only use the
  -- approximate background for computing the fading trail colors.
  local base = color({ "Normal", "NormalFloat", "CursorLine" }, "bg")
  api.nvim_set_hl(ns, "NormalFloat", { link = "Normal" })
  for _, group in ipairs({ "Normal", unpack(accents) }) do
    local fg = color({ group, "Normal" })
    for i, strength in ipairs({ 0.12, 0.19, 0.27, 0.38, 0.55, 0.76, 1 }) do
      local fallback = i <= 3 and "Comment" or group
      local tint = base and fg and Snacks.util.blend(fg, base, strength) or color(fallback)
      local terminal = api.nvim_get_hl(0, { name = fallback, link = false })
      api.nvim_set_hl(ns, "Rain" .. i .. group, { fg = tint, ctermfg = terminal.ctermfg, bold = i >= 6 })
    end
  end

  local function highlight(name, foreground, background)
    local fg = api.nvim_get_hl(0, { name = foreground, link = false })
    local bg = api.nvim_get_hl(0, { name = background, link = false })
    api.nvim_set_hl(ns, name, {
      fg = fg.fg, bg = bg.bg, ctermfg = fg.ctermfg, ctermbg = bg.ctermbg, bold = true,
    })
  end
  for kind, group in pairs({
    Type = "Type", File = "Directory", Meta = "Comment", Link = "Function",
    Code = "Normal", Old = "Removed", New = "Added",
  }) do
    highlight("RainIdle" .. kind, group, "CursorLine")
  end
  highlight("RainFocus", "Normal", "Visual")
  highlight("RainFile", "Directory", "CursorLine")
  highlight("RainPlus", "Added", "CodeDiffLineInsert")
  highlight("RainMinus", "Removed", "CodeDiffLineDelete")
  highlight("RainAdded", "Normal", "CodeDiffLineInsert")
  highlight("RainRemoved", "Normal", "CodeDiffLineDelete")
end

api.nvim_create_autocmd("ColorScheme", { callback = function()
  if active then palette() end
end })

-- The falling columns use single-cell glyphs. Keep the original Unicode in
-- the bright horizontal diff, clipping by terminal cells rather than bytes.
local function clip(text, width)
  if width < 1 then return "" end
  text = vim.fn.strcharpart(text, 0, width + 1):gsub("%c", " ")
  if vim.fn.strdisplaywidth(text) <= width then return text end
  local n = width - 1
  while n > 0 and vim.fn.strdisplaywidth(vim.fn.strcharpart(text, 0, n)) >= width do n = n - 1 end
  return vim.fn.strcharpart(text, 0, n) .. "…"
end

local function sample(view, text)
  local code = text:gsub("[^!-~]", "")
  if #code == 0 then return end
  view.samples[view.next] = code:sub(1, 4096)
  view.next = view.next % 32 + 1
end

local function resize(view)
  local w, h = vim.o.columns, math.max(1, vim.o.lines - vim.o.cmdheight)
  api.nvim_win_set_config(view.win, { relative = "editor", row = 0, col = 0, width = w, height = h })
  view.w, view.h = w, h
  cards.resize(view)
  local lines = {}
  for i = 1, h do lines[i] = "" end
  vim.bo[view.buf].modifiable = true
  api.nvim_buf_set_lines(view.buf, 0, -1, false, lines)
  vim.bo[view.buf].modifiable = false
  view.streams = {}
  local x = 1
  while x < w do
    local len = random(6, math.max(9, math.min(38, h)))
    local depth = random(3, 7)
    view.streams[#view.streams + 1] = {
      x = x, length = len, depth = depth, speed = random(2, 8) + depth, accent = accents[random(#accents)],
      offset = random(0, h + len), period = len + random(3, 18), seed = random(1, 9999),
    }
    local stream = view.streams[#view.streams]
    stream.gap = math.min(w - x, random(1, 3))
    x = x + stream.gap
  end
end

local colors = {
  lua = "Function", ts = "Type", tsx = "Type", js = "Keyword", jsx = "Keyword",
  go = "Type", py = "Keyword", rs = "Function", vue = "Function", css = "Keyword",
}

-- Assign each stream a file until it travels off screen. The extension
-- determines the accent, recent activity its intensity, speed and width.
local function assign(view, s)
  local sources = view.atlas.sources
  local source = sources[random(math.max(1, #sources))]
  local stats = source and view.atlas.stats[source.path]
  s.code = source and #source.code > 0 and source.code or view.source
  if #view.samples > 0 and random(3) == 1 then s.code = view.samples[random(#view.samples)] end
  local ext = source and source.path:match("%.([^.]+)$")
  s.color = colors[ext] or s.accent
  s.bright = math.min(7, s.depth + (stats and os.time() - stats.at < 86400 * 7 and 1 or 0))
  s.rate = s.speed + (stats and math.min(6, #stats.commits) or 0)
  s.width = stats and stats.size >= 20 and math.min(s.gap, 2) or 1
end

local function emit(view, path, line, lines, text)
  local t = view.time
  view.live_until = t + 15
  view.page = nil
  for _, row in ipairs(lines) do
    row[2] = row[2]:gsub("\t", "  "):gsub("\r$", "")
    sample(view, row[2])
  end
  local card = {
    title = path .. ":" .. line, lines = lines, start = t,
    hit = { path = path, line = line, col = 0, match = "", text = text },
  }
  cards.add(view, card)
  if view.searches < 2 and t >= (view.searched[path] or 0) then
    view.searches = view.searches + 1
    if vim.tbl_count(view.searched) >= 64 then view.searched = {} end
    view.searched[path] = t + 4
    view.atlas.related(path, lines, function(hits)
      card.matches = { hits[1], hits[2] }
      view.searches = view.searches - 1
    end)
  end
end

local function discover(view, step)
  if view.time < view.live_until or view.paused or view.loading or view.atlas.sampling then return end
  view.loading = true
  local index = view.index + step
  view.atlas.page(index, function(rows)
    view.loading = false
    if view.paused or view.time < view.live_until then return end
    if rows then
      -- Alternate regions while keeping each discovery fixed through resize.
      view.page = { start = view.time, rows = rows, x = 0.15 + (index * 0.43) % 0.7, y = 0.26 + (index * 0.31) % 0.5 }
      view.index, view.due = index, view.time + cards.duration
    else
      if #view.atlas.sources > 0 or next(view.atlas.stats) then view.index = index end
      view.due = view.time + 0.4
    end
  end)
end

local function background(view, draw, dt, dim)
  local h = view.h
  local rows = {}
  for y = 1, h - 1 do rows[y] = { col = 0 } end
  local wave = view.ripple and (view.time - view.ripple) * view.w * 0.44
  for _, s in ipairs(view.streams) do
    if not s.code or (s.code == view.source and #view.atlas.sources > 0) then assign(view, s) end
    s.offset = s.offset + dt * s.rate * view.energy
    if s.offset >= h + s.length then
      s.offset = s.offset - h - s.length
      assign(view, s)
    end
    local head = floor(s.offset)
    local arrived = head % s.period
    local cycle = floor(head / s.period)
    for bottom = arrived, h + s.length, s.period do
      for y = math.max(1, bottom - s.length + 1), math.min(h - 1, bottom) do
        local distance = bottom - y
        local shade = s.bright - math.ceil((distance / s.length) ^ 0.8 * (s.bright - 1))
        if wave and math.abs(math.sqrt((s.x - view.w / 2)^2 + (2 * y - h)^2) - wave) < 3 then shade = 7 end
        if dim[y - 1] and dim[y - 1][s.x] then shade = math.max(1, shade - 3) end
        local pos = (s.seed + y + cycle * 17) % #s.code + 1
        local row = rows[y]
        local glyph = s.code:sub(pos, pos + s.width - 1)
        row[#row + 1] = { string.rep(" ", s.x - row.col) .. glyph, "Rain" .. shade .. s.color }
        row.col = s.x + #glyph
      end
      cycle = cycle - 1
    end
  end
  for y, row in ipairs(rows) do
    row.col = nil
    if #row > 0 then draw(y - 1, 0, row, 10) end
  end
end

local function paint(view, dt)
  local t, w, h = view.time, view.w, view.h
  api.nvim_buf_clear_namespace(view.buf, ns, 0, -1)
  local function draw(y, x, chunks, priority)
    if y < 0 or y >= h or x >= w then return end
    api.nvim_buf_set_extmark(view.buf, ns, y, 0, {
      virt_text_win_col = x, virt_text = chunks, priority = priority,
    })
  end
  local dim = cards.paint(view, draw, clip)
  background(view, draw, dt or 0, dim)

  local live = t < view.live_until
  local label = view.paused and "  PAUSED  " or live and "  LIVE  " or "  IDLE  "
  local hint = view.paused and "Tab select   Enter preview   Esc resume  "
    or (live and "" or "[ ] browse   ") .. "Space pause   Esc return  "
  if w < #hint + #label + 16 then hint = view.paused and "Esc resume " or "Esc return " end
  local name = view.ripple and "HEAD  " .. view.head:sub(1, 7) or view.name
  draw(h - 1, 0, { { label, "Rain6Type" }, { "CODE RAIN", "Rain5Normal" },
    { "   " .. clip(name, w - #label - #hint - 15), "Rain4Normal" } }, 80)
  if w > #hint + #label + 10 then draw(h - 1, w - #hint, { { hint, "Rain5Normal" } }, 90) end
end

local function close(view)
  if active ~= view then return end
  active = nil
  view.atlas.stop()
  if view.preview and api.nvim_win_is_valid(view.preview) then api.nvim_win_close(view.preview, true) end
  if view.timer and not view.timer:is_closing() then view.timer:close() end
  local return_focus = api.nvim_get_current_win() == view.win
  if api.nvim_win_is_valid(view.win) then api.nvim_win_close(view.win, true) end
  if return_focus and api.nvim_win_is_valid(view.origin) then
    api.nvim_set_current_win(view.origin)
    if api.nvim_get_current_buf() == view.original_buf and view.cursor[1] <= api.nvim_buf_line_count(0) then
      api.nvim_win_set_cursor(0, view.cursor)
    end
  end
end

function M.toggle(state)
  if active then return close(active) end
  local origin = api.nvim_get_current_win()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "review-rain"
  vim.b[buf].snacks_main = false
  local win = api.nvim_open_win(buf, true, {
    relative = "editor", row = 0, col = 0, width = 1, height = 1,
    style = "minimal", border = "none", zindex = 120,
  })
  local view = {
    original_buf = api.nvim_win_get_buf(origin), cursor = api.nvim_win_get_cursor(origin),
    buf = buf, win = win, origin = origin, time = 0, cards = {}, live_until = 0,
    due = 0, index = -1, energy = idle_speed, searches = 0, searched = {}, zindex = 150,
    valid = function() return active and active.win == win end,
    name = state.project or state.name,
    source = "01{}<>[]+-=():;/rvim", samples = {}, next = 1,
  }
  active = view
  vim.wo[win].winbar, vim.wo[win].winfixbuf, vim.wo[win].wrap = "", true, false
  palette()
  api.nvim_win_set_hl_ns(win, ns)
  resize(view)
  local pending = {}
  local last, last_live = now(), false
  local function receive(callback, ...)
    if not view.paused then return callback(...) end
    if #pending < 16 then table.insert(pending, { callback, ... }) end
  end
  local function ripple(head)
    last_live = false
    view.ripple, view.head = view.time, head
    view.cards, view.searched, view.live_until = {}, {}, 0
    view.page, view.due = nil, view.time
    view.index = -1
  end
  view.atlas = require("review.rain_feed").start(state,
    function(text) sample(view, text) end,
    function(...) receive(emit, view, ...) end,
    function(head)
      pending = {}
      receive(ripple, head)
    end)
  view.read = view.atlas.read
  local function pause()
    view.paused, view.selected = not view.paused, 1
    if not view.paused then
      for _, event in ipairs(pending) do event[1](unpack(event, 2)) end
      pending = {}
    end
    last = now()
    paint(view)
  end
  local function map(key, action)
    vim.keymap.set("n", key, action, { buffer = buf, nowait = key ~= "<Space>", silent = true })
  end
  vim.b[buf].which_key_disable = true
  map("q", function() close(view) end)
  map("<Space>rm", function() close(view) end)
  map("<Space>", pause)
  map("<Esc>", function() if view.paused then pause() else close(view) end end)
  map("]", function() discover(view, 1) end)
  map("[", function() discover(view, -1) end)
  map("<Tab>", function()
    if not view.paused then return pause() end
    view.selected = view.selected % math.max(1, #view.visible) + 1
    paint(view)
  end)
  map("<CR>", function()
    if not view.paused then pause() end
    local hit = view.visible[view.selected]
    if hit then require("review.reference").open(view, hit, hit.revision) end
  end)
  api.nvim_create_autocmd("WinLeave", { buffer = buf, callback = vim.schedule_wrap(function()
    local current = api.nvim_get_current_win()
    if current ~= win and current ~= view.preview then close(view) end
  end) })
  local function tick()
    if active ~= view then return end
    if not api.nvim_win_is_valid(win) then return close(view) end
    if view.w ~= vim.o.columns or view.h ~= math.max(1, vim.o.lines - vim.o.cmdheight) then
      -- A layout refresh can clone the current scratch buffer into a
      -- regular split after the preview (the previous window) was closed.
      for _, other in ipairs(vim.fn.win_findbuf(buf)) do
        if other ~= win and api.nvim_win_get_tabpage(other) == api.nvim_win_get_tabpage(win)
          and api.nvim_win_get_config(other).relative == "" then
          api.nvim_win_close(other, true)
        end
      end
      resize(view)
      if not view.preview and api.nvim_get_current_win() ~= win then api.nvim_set_current_win(win) end
      if view.paused then paint(view) end
    end
    if view.paused and not view.preview and api.nvim_get_current_win() ~= win then return close(view) end
    if not view.paused then
      local current = now()
      local dt = current - last
      last, view.time = current, view.time + dt
      if view.ripple and view.time - view.ripple > 3 then view.ripple = nil end
      if last_live and view.time >= view.live_until then
        view.atlas.resample()
        view.due = view.time
      end
      last_live = view.time < view.live_until
      local speed = last_live and live_speed or idle_speed
      view.energy = view.energy + (speed - view.energy) * math.min(1, dt * 2)
      if view.time >= view.due then discover(view, 1) end
      paint(view, dt)
    end
    view.timer = vim.defer_fn(tick, 70)
  end
  tick()
end

return M
