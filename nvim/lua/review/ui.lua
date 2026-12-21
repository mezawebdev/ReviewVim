local api = vim.api
local M = {}

local function text(value)
  return (tostring(value):gsub("%%", "%%%%"):gsub("%c", " "))
end

function M.info(state, keys)
  local function row(key, description)
    return ("  %-15s%s"):format(key:gsub("<leader>", "Space "), description)
  end
  local range = (state.ancestor or "?"):sub(1, 12) .. " → " .. (state.head or "?"):sub(1, 12)
  local lines = {
    "  " .. state.name .. "   /   " .. (state.branch or "?") .. " → " .. (state.base or "?"),
    "  " .. range .. (state.snapshot and "   committed snapshot" or "   live working files"),
    state.trusted and "  Trusted • checks use files on disk" or "  Restricted • restart with --trust for LSP and checks",
    state.editable and "  Edits write to this checkout" or "  Read only • --trust --edit to write",
    "",
    row(keys.focus, "Focus changed files"),
    row(keys.prev_file .. "  " .. keys.next_file, "Previous / next file"),
    row(keys.prev_hunk .. "  " .. keys.next_hunk, "Previous / next hunk"),
    row(keys.layout, "Side by side / inline"),
    row(keys.source, "Full source / return to diff"),
    row(keys.hover .. "  " .. keys.definition .. "  " .. keys.references, "Hover / definition / references"),
    row(keys.detail, "Explain diagnostic"),
    row(keys.check, "Type-check project"),
    row(keys.help, "Search all keybindings"),
    row(keys.quit, "Quit review"),
  }
  vim.lsp.util.open_floating_preview(lines, "text", {
    border = "rounded", title = " Review.nvim ", focus_id = "review-help", max_width = 72,
  })
end

function M.setup(state)
  local colors = require("tokyonight.colors").setup()
  api.nvim_set_hl(0, "ReviewMode", { fg = colors.bg, bg = colors.teal, bold = true })
  api.nvim_set_hl(0, "ReviewLabel", { fg = colors.blue, bg = colors.bg_statusline, bold = true })
  api.nvim_set_hl(0, "ReviewOld", { fg = colors.red, bold = true })
  api.nvim_set_hl(0, "ReviewNew", { fg = colors.green, bold = true })
  api.nvim_create_autocmd("User", {
    pattern = "CodeDiffRender",
    callback = function(event)
      local session = require("codediff").get_session(event.data.tabpage)
      if not session then return end
      local function label(side, hl, title)
        if side.winid and api.nvim_win_is_valid(side.winid) then
          local mark = state.editable and not side.revision and "%m" or ""
          vim.wo[side.winid].winbar = " %#" .. hl .. "#" .. title .. "%*  %<" .. text(side.path or "") .. mark
        end
      end
      if session.layout ~= "inline" then
        label(session.original, "ReviewOld", "BASE · " .. state.ancestor:sub(1, 7))
      end
      label(session.modified, "ReviewNew", state.snapshot and "HEAD" or "WORKTREE")
    end,
  })

  function M.statusline()
    local wide = vim.o.columns >= 115
    local mode = state.snapshot and "SNAPSHOT" or (state.dirty and "LIVE + LOCAL" or "LIVE")
    local source = api.nvim_get_current_tabpage() ~= state.tab
    if source then mode = "SOURCE" end
    local lead = "%#ReviewMode# " .. mode .. " %* "
    local project = wide and (text(state.name) .. "  ") or ""
    local branch = text(state.branch or "") .. " → " .. text(state.base or "")
    if source and vim.bo.buftype == "" then branch = "%f%m" end
    local rev = wide and not source and ("  " .. (state.head or ""):sub(1, 8)) or ""
    local info = state.trusted and (state.editable and "EDIT" or "RO") or "RO · --trust for LSP"
    local clients = vim.lsp.get_clients({ bufnr = 0 })
    if #clients > 0 and wide then info = "LSP " .. #clients .. "  " .. info end
    local count = vim.diagnostic.count(0)
    local errors = (count[1] or 0) + (count[2] or 0)
    if errors > 0 then info = "issues " .. errors .. "  " .. info end
    local checks = state.check and ("  " .. state.check) or ""
    local hint = wide and "  Space rh · help " or " "
    return lead .. project .. "%<%#ReviewLabel#" .. branch .. "%*" .. rev .. "%=" .. info .. checks .. "  %l:%c" .. hint
  end
  vim.o.statusline = "%!v:lua.require'review.ui'.statusline()"
end

return M
