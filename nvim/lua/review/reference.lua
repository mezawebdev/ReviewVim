-- Keep the reference separate from real file buffers and the editor's jump list.
local api = vim.api
local ns = api.nvim_create_namespace("review.reference")
local M = {}

function M.open(panel, hit, revision, jump)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.b[buf].snacks_main = false
  api.nvim_buf_set_lines(buf, 0, -1, false, { "Loading reference…" })
  local width = math.max(1, math.min(120, vim.o.columns - 8))
  local height = math.max(1, math.min(36, vim.o.lines - 8))
  local hint = " Enter open in editor   Esc back to Blast Radius "
  if width < #hint + 2 then hint = " Enter open   Esc back " end
  if not jump then hint = " Esc back to Code Rain " end
  local win = api.nvim_open_win(buf, true, {
    relative = "editor", style = "minimal", border = "rounded", zindex = panel.zindex,
    width = width, height = height, row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - width) / 2) - 1),
    title = hint, title_pos = "center", footer = (" %s:%d "):format(hit.path:gsub("%c", " "), hit.line),
  })
  panel.preview = win
  vim.wo[win].winbar, vim.wo[win].winfixbuf = "", true
  vim.wo[win].wrap, vim.wo[win].foldenable = false, false
  vim.wo[win].number, vim.wo[win].cursorline = true, true
  local loaded = false
  local function close()
    if panel.preview == win then panel.preview = nil end
    if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
  end
  local function back()
    close()
    if panel.valid() then api.nvim_set_current_win(panel.win) end
  end
  local opts = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set("n", "q", back, opts)
  vim.keymap.set("n", "<Esc>", back, opts)
  if jump then
    vim.keymap.set("n", "<CR>", function()
      local pos = loaded and api.nvim_win_get_cursor(win) or { hit.line, hit.col }
      close()
      jump(pos)
    end, opts)
  end
  api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = vim.schedule_wrap(close) })

  local function failed(message)
    if not api.nvim_win_is_valid(win) then return end
    close()
    vim.notify(message, vim.log.levels.WARN)
  end
  local function show(lines)
    if not api.nvim_win_is_valid(win) or panel.preview ~= win then return end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].filetype = vim.filetype.match({ filename = hit.path, buf = buf }) or ""
    require("review.audit").lock(buf)
    local line = lines[hit.line]
    if hit.match ~= "" and line and line:sub(hit.col + 1, hit.col + #hit.match) == hit.match then
      api.nvim_buf_set_extmark(buf, ns, hit.line - 1, hit.col, {
        end_col = hit.col + #hit.match, hl_group = "IncSearch", priority = 200,
      })
    end
    api.nvim_win_set_cursor(win, { math.min(hit.line, api.nvim_buf_line_count(buf)), hit.col })
    api.nvim_win_call(win, function() vim.cmd("normal! zvzz") end)
    loaded = true
  end
  if panel.read then
    vim.bo[buf].modifiable = false
    return panel.read(hit, show, failed)
  end
  if revision then
    vim.bo[buf].modifiable = false
    return require("review.diff").read_blob(revision, hit.path, show, failed)
  end
  local path = require("review").root .. "/" .. hit.path
  local stat = vim.uv.fs_lstat(path)
  if not stat or stat.type ~= "file" then return failed("File no longer available: " .. hit.path) end
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then return failed(lines) end
  show(lines)
end

return M
