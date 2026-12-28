-- Foreground text stays anchored. Only the reveal, dissolve and background
-- change while a discovery or saved hunk is on screen.
local M = { duration = 11 }
local floor, min, max = math.floor, math.min, math.max

-- Reserve enough rows for a filename, six diff lines and two connections.
-- Prefer spare space around each hunk over filling the entire screen.
function M.resize(view)
  view.cols = max(1, min(3, floor(view.w / 62)))
  view.rows = max(1, min(3, floor((view.h - 1) / 12)))
  local capacity = view.cols * view.rows
  while #view.cards > capacity do table.remove(view.cards, 1) end
  for i, card in ipairs(view.cards) do card.slot = i - 1 end
  view.next_slot = #view.cards % capacity
end

function M.add(view, card)
  local busy = {}
  for i, previous in ipairs(view.cards) do
    if previous.title == card.title then
      card.slot = previous.slot
      table.remove(view.cards, i)
      break
    end
    busy[previous.slot] = true
  end
  if not card.slot then
    local capacity = view.cols * view.rows
    if #view.cards == capacity then
      card.slot = table.remove(view.cards, 1).slot
    else
      card.slot = view.next_slot
      while busy[card.slot] do card.slot = (card.slot + 1) % capacity end
    end
    view.next_slot = (card.slot + 1) % capacity
  end
  table.insert(view.cards, card)
end

-- Replace only printable ASCII, preserving spaces and multibyte characters
-- so decoding never changes the display width or breaks a glyph.
local glyphs = "01$%+=?@#*/{}<>[]"
local function decode(text, progress, tick)
  if progress >= 1 then return text end
  local fixed = floor(#text * progress)
  return (text:gsub("()([!-~])", function(i, c)
    if i <= fixed then return c end
    local at = (i * 7 + tick * 5 + c:byte()) % #glyphs + 1
    return glyphs:sub(at, at)
  end))
end

local function width(rows, first, last, limit)
  local size = 0
  for i = first, last do
    size = max(size, vim.fn.strdisplaywidth(vim.fn.strcharpart(rows[i][1], 0, limit)) + 5)
  end
  return min(limit, size)
end

-- On wide screens the linked files can sit beside their source. When
-- space is tight keep the same reading and selection order in one tree.
local function discovery(view, line)
  local page = view.page
  local rows, w, h = page.rows, view.w, view.h - 1
  local age = view.time - page.start
  if age >= M.duration then return end
  local split = #rows + 1
  while split > 1 and rows[split - 1][2] == "Link" do split = split - 1 end
  local left = width(rows, 1, split - 1, w)
  local right = width(rows, split, #rows, w)
  local paired = right > 0 and w >= left + right + 16 and h >= #rows
  local extent = paired and left + right + 8 or max(left, right)
  local x = floor((w - extent) * page.x)
  local y = floor(max(0, h - #rows) * page.y)
  for i, row in ipairs(rows) do
    local branch = paired and i >= split
    local prefix = i == 1 and " ┌ " or i == #rows and " └─ " or row[2] == "Link" and " ├─ " or " │ "
    if paired and i == split - 1 then prefix = " └─ " end
    if branch and i == split then prefix = " ┌─ " end
    local col = branch and x + left + 8 or x
    local top = branch and y + i - split + 2 or y + i - 1
    line(top, col, w - col, prefix, row[1], "RainIdle" .. row[2], row[3], age, (i - 1) * 0.14)
  end
end

local function live(view, line)
  local w, h = floor(view.w / view.cols), floor((view.h - 1) / view.rows)
  for i = #view.cards, 1, -1 do
    local card = view.cards[i]
    local age = view.time - card.start
    if age >= M.duration then
      table.remove(view.cards, i)
    else
      local inset = min(4, floor(w / 16))
      local x = (card.slot % view.cols) * w + inset
      local y = floor(card.slot / view.cols) * h + max(0, floor((h - 9) / 2))
      local span = w - inset * 2
      line(y, x, span, " ┌ ", card.title, "RainFile", card.hit, age, 0)
      for j, row in ipairs(card.lines) do
        local add = row[1] == "+"
        line(y + j, x, span, " │ " .. row[1] .. " ", row[2], add and "RainAdded" or "RainRemoved",
          nil, age, j * 0.07, add and "RainPlus" or "RainMinus")
      end
      if not view.paused then card.links = card.matches end
      for j, hit in ipairs(card.links or {}) do
        line(y + #card.lines + j, x, span, j == #card.links and " └─ " or " ├─ ",
          hit.path .. ":" .. hit.line, "RainIdleLink", hit, age, 0.6 + j * 0.15)
      end
    end
  end
end

function M.paint(view, draw, clip)
  local dim = {}
  view.visible = {}
  local function line(y, x, limit, prefix, text, group, hit, age, delay, sign)
    if y < 0 or y >= view.h - 1 or limit < 1 or age < delay then return end
    local remaining = M.duration - age
    local reveal = group == "RainFile" and 0.2 or sign and 0.24 or 0.38
    local progress = min(1, (age - delay) / reveal, remaining / 0.65)
    if view.paused then progress = 1 end
    if hit then
      table.insert(view.visible, hit)
      if view.paused and view.selected == #view.visible then prefix, group = " ▸ ", "RainFocus" end
    end
    prefix = clip(prefix, limit)
    local room = limit - vim.fn.strdisplaywidth(prefix)
    local body = clip(text .. " ", room)
    if progress < 1 then
      body = decode(body, progress, floor(age * 15))
      if remaining < 0.65 then
        group = "Rain" .. (1 + floor(progress * 5)) .. "Normal"
        sign = nil
      end
    end
    draw(y, x, { { prefix, sign or group }, { body, group } }, 60)
    -- Attenuate the surrounding rain without painting a solid panel over it.
    local edge = x + vim.fn.strdisplaywidth(prefix .. body)
    for row = y - 1, y + 1 do
      dim[row] = dim[row] or {}
      for col = max(0, x - 4), min(view.w - 1, edge + 3) do dim[row][col] = true end
    end
  end
  if view.page then discovery(view, line) end
  live(view, line)
  return dim
end

return M
