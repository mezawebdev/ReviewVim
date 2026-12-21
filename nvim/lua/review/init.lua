local api = vim.api
local diff = require("codediff")
local M = {
  trusted = vim.env.REVIEW_TRUST == "1",
  editable = vim.env.REVIEW_EDIT == "1",
  root = vim.fn.getcwd(),
  name = vim.env.REVIEW_NAME or "workspace",
  status = "Resolving branch…",
}

local function landing(message)
  M.status = message
  local buf = M.landing
  if not api.nvim_buf_is_valid(buf) then return end
  vim.bo[buf].modifiable = true
  local lines = { "", "   REVIEW.NVIM    /    " .. M.name, "" }
  for _, line in ipairs(vim.split(message, "\n", { plain = true })) do
    table.insert(lines, "   " .. line)
  end
  vim.list_extend(lines, { "", "   Space ?   keybindings      Space ff   files      :qa   quit" })
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

-- Keep jumps and picker results out of CodeDiff's managed windows.
function M.open_source_tab()
  if not api.nvim_tabpage_is_valid(M.source_tab) then
    vim.cmd.tabnew()
    M.source_tab = api.nvim_get_current_tabpage()
  else
    api.nvim_set_current_tabpage(M.source_tab)
  end
end

function M.source()
  local session = diff.get_session()
  if not session then
    if M.tab and api.nvim_tabpage_is_valid(M.tab) then api.nvim_set_current_tabpage(M.tab) end
    return
  end
  local side = session.modified
  if not side.path or not side.winid or not api.nvim_win_is_valid(side.winid) then
    vim.notify("No proposed file for this change", vim.log.levels.WARN)
    return
  end
  local path = vim.fs.joinpath(M.root, side.path)
  if vim.fn.filereadable(path) ~= 1 then
    vim.notify("This file is absent from the checkout", vim.log.levels.WARN)
    return
  end
  local cursor = api.nvim_win_get_cursor(side.winid)
  M.open_source_tab()
  local buf = vim.fn.bufadd(path)
  vim.bo[buf].buflisted = true
  api.nvim_win_set_buf(0, buf)
  cursor[1] = math.min(cursor[1], api.nvim_buf_line_count(0))
  api.nvim_win_set_cursor(0, cursor)
  vim.cmd.normal({ "zz", bang = true })
  if M.snapshot then vim.notify("Working file • lines may differ from HEAD") end
  return true
end

function M.setup()
  M.source_tab = api.nvim_get_current_tabpage()
  M.landing = api.nvim_get_current_buf()
  vim.bo.buftype = "nofile"
  vim.bo.bufhidden = "wipe"
  vim.bo.buflisted = false
  local keys = require("review.keys")
  local narrow = vim.o.columns < 110
  diff.setup({
    diff = { filler_text = " ", compact = true, compact_context_lines = 5, disable_inlay_hints = false },
    explorer = {
      initial_focus = "modified", focus_on_select = true, view_mode = "tree",
      width = math.min(45, math.max(30, math.floor(vim.o.columns * 0.24))),
      hidden = narrow, untracked = "no", auto_refresh = false,
      line_stats = { enabled = true },
    },
    keymaps = {
      view = {
        toggle_explorer = keys.files, focus_explorer = keys.focus, toggle_layout = keys.layout,
        toggle_compact = keys.context, next_file = keys.next_file, prev_file = keys.prev_file,
        next_hunk = keys.next_hunk, prev_hunk = keys.prev_hunk,
        toggle_stage = false, stage_hunk = false, unstage_hunk = false, discard_hunk = false,
        diff_get = false, diff_put = false, toggle_staged_view = false, open_in_prev_tab = false,
        quit = false,
      },
      explorer = { stage_all = false, unstage_all = false, restore = false },
    },
  })
  require("review.ui").setup(M)
  require("review.tools").setup(M)
  keys.setup(M)
  api.nvim_create_autocmd("User", {
    pattern = "CodeDiffOpen",
    callback = function(event)
      M.tab = event.data.tabpage
      landing("Press Space rs to return to the review.")
      M.status = nil
    end,
  })
  api.nvim_create_autocmd("VimEnter", {
    once = true,
    callback = function()
      landing(M.status)
      require("review.git").resolve(M, function()
        if M.empty and (M.snapshot or not M.dirty) then
          return landing("No committed changes against " .. M.base .. ". Try rvim --base <branch>.")
        end
        landing("Opening " .. M.branch .. " → " .. M.base .. "…")
        diff.open({
          git_root = M.root,
          original_revision = M.ancestor,
          modified_revision = M.snapshot and M.head or nil,
          layout = vim.env.REVIEW_LAYOUT or "side-by-side",
        })
        if M.dirty then
          vim.notify(M.snapshot and "Tracked edits excluded • reviewing committed HEAD. Use --live to include edits."
            or "Live review includes tracked edits.", vim.log.levels.WARN)
        end
      end, landing)
    end,
  })
end

return M
