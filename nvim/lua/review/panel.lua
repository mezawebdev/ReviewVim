-- Floating lists and pinned splits carry each destination independently
-- of their rendered label, including filenames containing spaces or colons.
local api = vim.api
local ns = api.nvim_create_namespace("review.list")
local M = {}

function M.open(title, filetype, select, dock)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = filetype
  local width = math.min(100, math.max(1, vim.o.columns - 8))
  local height = math.min(22, math.max(1, vim.o.lines - 8))
  local win = api.nvim_open_win(buf, not dock, dock and dock.split or {
    relative = "editor", style = "minimal", border = "rounded",
    width = width, height = height, row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2) - 1,
    title = " " .. title .. " ", footer = " Enter open   q close ", footer_pos = "right",
  })
  vim.wo[win].wrap, vim.wo[win].cursorline = false, true
  vim.wo[win].winbar = dock and (" " .. title) or ""
  if dock then
    for key, value in pairs({
      number = false, relativenumber = false, list = false, signcolumn = "no", statuscolumn = "",
      foldcolumn = "0", foldenable = false, winfixheight = true, winfixbuf = true,
      scrolloff = 0, sidescrolloff = 0, cursorlineopt = "line",
    }) do vim.wo[win][key] = value end
    vim.b[buf].snacks_main = false
  end
  local rows = {}
  local function valid()
    return api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf
  end
  local function close()
    if valid() then api.nvim_win_close(win, true) end
  end
  local function current()
    return rows[api.nvim_win_get_cursor(win)[1]]
  end
  local function choose()
    local row = current()
    if not row or not row.path then return end
    -- Docked actions decide whether to leave the list or preview in place.
    if not dock then close() end
    select(row)
  end
  local function move(direction)
    local i = api.nvim_win_get_cursor(win)[1] + direction
    while rows[i] do
      if rows[i].path then return api.nvim_win_set_cursor(win, { i, 0 }) end
      i = i + direction
    end
  end
  local function map(key, action)
    vim.keymap.set("n", key, action, { buffer = buf, silent = true, nowait = true })
  end
  map("q", dock and dock.focus or close)
  map("<Esc>", dock and dock.focus or close)
  map("<CR>", choose)
  map("<2-LeftMouse>", choose)
  map("j", function() move(1) end)
  map("k", function() move(-1) end)
  if not dock then
    api.nvim_create_autocmd("BufLeave", { buffer = buf, once = true, callback = vim.schedule_wrap(close) })
  end

  local function draw(next_rows)
    if not valid() then return end
    local selected = api.nvim_get_current_win() == win and current()
    local lines, cursor = {}, nil
    rows = next_rows
    for i, row in ipairs(rows) do
      lines[i] = row.text:gsub("%c", " ")
      if row.path and (not cursor or row == selected) then cursor = i end
    end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for i, row in ipairs(rows) do
      if row.hl then
        api.nvim_buf_set_extmark(buf, ns, i - 1, 0, {
          end_col = row.prefix or #lines[i], hl_group = row.hl,
        })
      end
    end
    api.nvim_win_set_cursor(win, { cursor or 1, 0 })
    if not selected then
      api.nvim_win_call(win, function() vim.fn.winrestview({ topline = 1, leftcol = 0 }) end)
    end
  end
  return { draw = draw, valid = valid, buf = buf, win = win, close = close }
end

return M
