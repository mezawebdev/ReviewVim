-- Use the same Git palette for the review range and the full Snacks tree.
local M = {}
local names = {
  A = "Added", M = "Modified", T = "Modified", D = "Deleted", R = "Renamed", C = "Copied",
  ["??"] = "Untracked", U = "Unmerged", ["!"] = "Unmerged",
}
local paths = {}

local function group(status)
  return "SnacksPickerGitStatus" .. (names[status] or "Modified")
end

function M.colors()
  for name, link in pairs({
    ReviewTabActive = "TabLineSel", ReviewTabInactive = "Comment", ReviewTabFill = "TabLineFill",
    SnacksPickerGitStatusAdded = "Added", SnacksPickerGitStatusModified = "Changed",
    SnacksPickerGitStatusDeleted = "Removed",
  }) do
    vim.api.nvim_set_hl(0, name, { link = link, default = true })
  end
end

-- Use a window-local bar so the same tabs sit above either explorer,
-- independently of Bufferline and the tree's scroll position.
function M.tabs(active, count, width)
  local function tab(id, label)
    local hl = id == active and "ReviewTabActive" or "ReviewTabInactive"
    return "%#" .. hl .. "#%" .. id .. "@v:lua.require'review.explorer'.click@ " .. label .. " %T"
  end
  local all, changes = "󰉋 All files", " Changes (" .. count .. ")"
  if width < 14 then
    all, changes = "All", "Diff"
  elseif width < 18 + #tostring(count) then
    all, changes = "All", "Changes"
  elseif width < 29 + #tostring(count) then
    all, changes = "All", "Changes (" .. count .. ")"
  end
  return tab(1, all) .. tab(2, changes) .. "%#ReviewTabFill#%="
end

function M.summary(ctx)
  local label = ctx.file_count == 0 and " No changed files" or " Review total"
  local stats = require("codediff.ui.explorer.formatters.stats").file_segments(ctx.stats)
  return {
    left = { { segments = { { text = label, hl = "CodeDiffExplorerTreeGroup" } } } },
    right = { { segments = stats } },
  }
end

function M.index(files)
  paths = {}
  for _, file in ipairs(files) do
    paths[file.path] = file.status
    local dir = vim.fs.dirname(file.path)
    while dir and dir ~= "." and dir ~= "/" do
      paths[dir] = paths[dir] and paths[dir] ~= file.status and "M" or file.status
      dir = vim.fs.dirname(dir)
    end
  end
end

-- Give filenames priority over line counts in a narrow Changes pane.
function M.file(ctx)
  ctx.status_hl = group(ctx.status)
  ctx.status_right_margin = 0
  local row = require("codediff.ui.explorer.formatters").file(ctx)
  row.min_gap = 1
  if #row.right > 1 then row.right[1].truncate_priority = 1 end
  row.left[2].segments[1].hl = ctx.status_hl
  return row
end

function M.folder(ctx)
  local row = require("codediff.ui.explorer.formatters").folder(ctx)
  row.left[2].segments[1].hl = group(paths[ctx.path])
  return row
end

function M.project(item, picker)
  -- A clean checkout has no worktree status. Supply the cumulative PR status
  -- on the display copy, leaving Snacks' real Git state and actions untouched.
  local state = require("review")
  local path = item.file and vim.fs.relpath(state.root, item.file)
  local status = paths[path]
  local xy = item.status
  if not xy and status then
    xy = status == "!" and "UU" or status == "??" and "??" or (" " .. (names[status] and status or "M"))
  end
  if not xy then return Snacks.picker.format.file(item, picker) end
  local git = require("snacks.picker.source.git").git_status(xy)
  local name = git.unmerged and "Unmerged" or git.status:gsub("^.", string.upper)
  local display = vim.tbl_extend("force", item, { status = xy, filename_hl = "SnacksPickerGitStatus" .. name })
  local row = Snacks.picker.format.file(display, picker)
  local file = state.by_path[path]
  local stats = file and file.line_stats
  if stats and not stats.binary then
    local counts = {}
    if stats.insertions > 0 then counts[#counts + 1] = { "+" .. stats.insertions .. " ", group("A") } end
    if stats.deletions > 0 then counts[#counts + 1] = { "-" .. stats.deletions .. " ", group("D") } end
    -- Leave room for the Git and diagnostic badges. Long names take priority.
    row[#row + 1] = { "", resolve = function(width)
      if #counts == 0 or width < Snacks.picker.highlight.offset(counts) + (item.severity and 4 or 2) then return {} end
      return { { virt_text = counts, virt_text_pos = "right_align", hl_mode = "combine" } }
    end }
  end
  return row
end

return M
