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
    "  " .. state.name .. "   /   " .. (state.branch or "?") .. " → " .. (state.base or "?"),
    "  " .. range .. (state.snapshot and "   committed snapshot" or "   live working files"),
    state.trusted and "  Trusted • checks use files on disk" or "  Restricted • restart with --trust for LSP and checks",
    "  Audit only • use nvim for edits",
    "",
    row("Space e / fe", "Toggle full project tree"),
    row("Space rb", "Switch all files / changes (t in tree)"),
    row(keys.focus, "Focus changed files"),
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
  }
  vim.lsp.util.open_floating_preview(lines, "text", {
    border = "rounded", title = " ReviewVim ", focus_id = "review-help", max_width = 72,
  })
end

function M.statusline(state, sections)
  local function filename()
    return text(state.path(0) or vim.fn.expand("%:."))
  end
  local function branch()
    if not state.branch then return "" end
    return text(state.branch .. (state.github and (" → " .. state.base) or ""))
  end
  local function context()
    if vim.b.review_base then return "BASE" end
    if state.snapshot then return vim.b.review_path and "SNAPSHOT" or "WORKTREE" end
    if vim.w.review_source == api.nvim_get_current_buf() then return "SOURCE" end
    return state.dirty and "LIVE + LOCAL" or ""
  end
  sections.lualine_a = { { "mode", fmt = function(mode) return vim.fn.mode() == "n" and "AUDIT" or mode end } }
  sections.lualine_b = { { branch, icon = "" } }
  sections.lualine_c = { filename }
  vim.list_extend(sections.lualine_x, { function() return state.check or "" end, context })
end

return M
