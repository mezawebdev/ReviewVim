local api = vim.api
local M = {}

local function text(value)
  return (tostring(value):gsub("%%", "%%%%"):gsub("%c", " "))
end

function M.info(state, keys)
  local function row(key, description)
    return ("  %-18s%s"):format(key:gsub("<leader>", "Space "), description)
  end
  local range = (state.ancestor or "?"):sub(1, 12) .. " → " .. (state.head or "?"):sub(1, 12)
  local lines = {
    row("Project", state.project or state.name),
    row("Review", state.branch or "?"),
    row("Base", state.base or "No comparison"),
    row("Repository", state.repository or state.root),
  }
  if state.linked then lines[#lines + 1] = row("Worktree", state.root) end
  vim.list_extend(lines, {
    state.ancestor and ("  " .. range .. (state.snapshot and "   committed snapshot"
      or state.watch and "   watching saved changes" or "   working files")) or ("  " .. (state.status or "")),
    state.trusted and "  Trusted • checks use files on disk" or "  Restricted • restart with --trust for LSP and checks",
    "  Read-only • use nvim for edits",
    "",
    row("Space e / fe", "Toggle full project tree"),
    row("Space rb", "Switch all files / changes (t in tree)"),
    row(keys.focus, "Focus changed files"),
    row(keys.dashboard, "Toggle bottom panels and Explorer previews"),
    row(keys.activity, "Recent activity"),
    row("Enter", "Preview a Blast Radius reference, then Enter to open or Esc to return"),
    row(keys.impact, "Show Blast Radius for the symbol under the cursor"),
    row("Tab / Shift-Tab", "Next / previous changed file"),
    row("H / L", "Previous / next open buffer"),
    row("Space - / |", "Split below / right"),
    row("Ctrl-h/j/k/l", "Focus adjacent window"),
    row("Ctrl-o", "Return from a jump"),
    row(keys.prev_hunk .. "  " .. keys.next_hunk, "Previous / next hunk"),
    row(keys.layout, "Inline / side by side"),
    row(keys.source, "Full source / return to diff"),
    row("Space gd", "Git diff hunks"),
    row("Space gh / gH", "File / repository history"),
    row(keys.hover .. "  " .. keys.definition .. "  " .. keys.references, "Hover / definition / references"),
    row(keys.detail, "Explain diagnostic"),
    row(keys.help, "Buffer keybindings"),
    row("Space sk", "Search all keybindings"),
    row(keys.quit, "Quit review"),
  })
  vim.lsp.util.open_floating_preview(lines, "text", {
    border = "rounded", title = " ReviewVim ", focus_id = "review-help", max_width = math.min(100, vim.o.columns - 6), wrap = true,
  })
end

-- Preserve both ends of long branch and worktree names (including SHA suffixes).
local function compact(value, width)
  local function size(s) return vim.fn.strdisplaywidth(s) end
  if size(value) <= width then return text(value) end
  local left, right = "", ""
  local count = vim.fn.strchars(value)
  for i = 0, count - 1 do
    local a = left .. vim.fn.strcharpart(value, i, 1)
    local b = vim.fn.strcharpart(value, count - i - 1, 1) .. right
    if size(a .. "…" .. b) > width then break end
    left, right = a, b
  end
  return text(left .. "…" .. right)
end

function M.statusline(state, sections)
  local function comparison()
    if not state.branch then return "" end
    local width = math.floor(vim.o.columns * 0.20)
    local source = compact(state.branch, width)
    if not state.base then return source end
    local local_base = state.branch == state.base or state.base == "HEAD"
    if local_base and not state.remote and not state.snapshot and #state.files > 0 then
      source = source .. " (local)"
    end
    local base = state.base
    if #base >= 40 and base:match("^%x+$") then base = base:sub(1, 10) end
    return source .. " → " .. compact(base, width)
  end
  local function workspace()
    local width = math.floor(vim.o.columns * 0.26)
    if state.linked then
      local folder = vim.fs.basename(state.root)
      local both = state.project .. " · WT: " .. folder
      if vim.fn.strdisplaywidth(both) <= width then return text(both) end
      return "WT: " .. compact(folder, width - 4)
    end
    return compact(state.project or state.name, width)
  end
  local function filename()
    local path = state.path(0)
    if not path then return "" end
    if vim.o.columns < 100 then path = vim.fs.basename(path) end
    return text(path)
  end
  local function context()
    if vim.b.review_base then return "BASE" end
    if state.snapshot then return vim.b.review_path and "SNAPSHOT" or "LOCAL" end
    if vim.w.review_source == api.nvim_get_current_buf() then return "SOURCE" end
    return state.check or ""
  end
  sections.lualine_a = { { "mode", fmt = function(mode) return mode == "NORMAL" and "REVIEW" or mode end } }
  sections.lualine_b = { comparison }
  sections.lualine_c = { filename }
  sections.lualine_x = { context }
  sections.lualine_y = {}
  sections.lualine_z = { { workspace, on_click = function()
    vim.schedule(function() M.info(state, require("review.keys")) end)
  end } }
end

return M
