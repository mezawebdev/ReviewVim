-- Snacks is the project tree. The optional CodeDiff tree also includes
-- deleted files. Both open selections in the last code window in this tab.
local api = vim.api
local state = require("review")
local decorations = require("review.decorations")
local M = {}
local result
local panels = {}

local function project()
  return Snacks.picker.get({ source = "explorer", tab = true })[1]
end

-- Swapping sidebar implementations makes Neovim redistribute the space
-- between splits. Restore only the real panes after the new layout is shown.
local function preserve_splits(sidebar)
  if not sidebar then return end
  local sizes = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if win ~= sidebar and api.nvim_win_get_config(win).relative == "" then
      sizes[#sizes + 1] = { win = win, width = api.nvim_win_get_width(win), height = api.nvim_win_get_height(win) }
    end
  end
  return function()
    for _, size in ipairs(sizes) do
      local win = size.win
      if api.nvim_win_is_valid(win) then
        if api.nvim_win_get_width(win) ~= size.width then api.nvim_win_set_width(win, size.width) end
        if api.nvim_win_get_height(win) ~= size.height then api.nvim_win_set_height(win, size.height) end
      end
    end
  end
end

local function code(win)
  if not win or not api.nvim_win_is_valid(win) or api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage()
    or api.nvim_win_get_config(win).relative ~= "" then return false end
  local buf = api.nvim_win_get_buf(win)
  return buf == state.landing or vim.bo[buf].buftype == "" or (vim.b[buf].review_path and not vim.b[buf].review_base)
end

local function follow(panel, win)
  if not code(win) then return end
  panel.target = win
  local path = state.path(api.nvim_win_get_buf(win))
  if path == panel.path then return end
  panel.path = path
  panel.tree:render()
  local node = panel.nodes[path]
  if node and node._line then api.nvim_win_set_cursor(panel.win, { node._line, 0 }) end
end

local function select(panel, split)
  local node = panel.tree:get_node()
  if not node then return end
  if node:is_foldable() then
    if node:is_expanded() then node:collapse() else node:expand() end
    panel.tree:render()
    return
  end
  M.focus_code()
  if split then vim.cmd[split]() end
  require("review.diff").open(state.by_path[node.data.path])
end

function M.focus_code()
  local picker = project()
  if picker and picker:is_focused() then return api.nvim_set_current_win(picker.main) end
  local panel = panels[api.nvim_get_current_tabpage()]
  if not panel or panel.win ~= api.nvim_get_current_win() then return end
  if code(panel.target) then return api.nvim_set_current_win(panel.target) end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if code(win) then return api.nvim_set_current_win(win) end
  end
  vim.cmd("rightbelow vnew")
end

local function mappings(panel)
  local function map(key, action, desc)
    vim.keymap.set("n", key, action, { buffer = panel.buf, desc = desc, silent = true })
  end
  for _, key in ipairs({ "<CR>", "o", "l", "<2-LeftMouse>" }) do
    map(key, function() select(panel) end, "Open change / toggle directory")
  end
  map("<C-v>", function() select(panel, "vsplit") end, "Open change to the right")
  map("<C-s>", function() select(panel, "split") end, "Open change below")
  map("t", M.toggle, "Switch to all files")
  map("q", function() M.changes(false) end, "Close changed files")
  local function collapse()
    local node = require("codediff.ui.lib.tree_utils").find_foldable_at_cursor(panel.tree)
    if not node then return end
    node:collapse()
    panel.tree:render()
    api.nvim_win_set_cursor(panel.win, { node._line, 0 })
  end
  map("h", collapse, "Collapse directory")
  map("zc", collapse, "Collapse directory")
  for _, key in ipairs({ "zR", "zM" }) do
    map(key, function()
      for _, node in ipairs(panel.tree:get_nodes()) do
        if key == "zR" then node:expand_recursively() else node:collapse_recursively() end
      end
      panel.tree:render()
    end, key == "zR" and "Expand all" or "Collapse all")
  end
end

function M.changes(focus)
  if not result then return vim.notify(state.status or "No changes") end
  local picker = project()
  local sidebar = picker and picker.layout.root.win
  local width = sidebar and api.nvim_win_get_width(sidebar) or 40
  local cwd = picker and picker:cwd() or state.root
  local restore = preserve_splits(sidebar)
  if picker then picker:close() end
  local tab = api.nvim_get_current_tabpage()
  local panel = panels[tab]
  if panel then
    if focus then return api.nvim_set_current_win(panel.win) end
    M.focus_code()
    return api.nvim_win_close(panel.win, true)
  end
  local target = api.nvim_get_current_win()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "codediff-explorer"
  vim.bo[buf].readonly = true
  local win = api.nvim_open_win(buf, false, { split = "left", win = -1, width = width })
  for key, value in pairs({
    winbar = decorations.tabs(2, #state.files),
    number = false, relativenumber = false, wrap = false, list = false, signcolumn = "no", statuscolumn = "",
    foldcolumn = "0", foldenable = false, winfixwidth = true, winfixbuf = true, cursorline = true,
  }) do vim.wo[win][key] = value end
  local tree = require("codediff.ui.explorer.tree")
  local nodes = tree.create_tree_data(result, state.root, state.ancestor)
  for _, node in ipairs(nodes) do node:expand_recursively() end
  local prepare = require("codediff.ui.explorer.nodes").prepare_node
  panel = { win = win, buf = buf, nodes = {}, cwd = cwd }
  panel.tree = require("codediff.ui.lib.tree")({
    bufnr = buf, nodes = nodes,
    prepare_node = function(node)
      return prepare(node, api.nvim_win_get_width(win), panel.path, "unstaged")
    end,
  })
  for _, item in ipairs(tree.get_all_files(panel.tree)) do panel.nodes[item.data.path] = item.node end
  panels[tab] = panel
  api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win), once = true, callback = function() panels[tab] = nil end,
  })
  mappings(panel)
  panel.tree:render()
  follow(panel, target)
  if focus then api.nvim_set_current_win(win) end
  -- Snacks removes its split on the next event loop turn.
  if restore then vim.schedule(function() if panels[tab] == panel then restore() end end) end
end

-- Keep Snacks' directory, search and ordinary file behavior. Reviewed paths
-- use the same first-hunk positioning and HEAD snapshots as Tab navigation.
local function confirm(picker, item, action)
  local file = item and not item.dir and state.by_path[vim.fs.relpath(state.root, item.file)]
  if not file or picker.input.filter.meta.searching or #picker:selected() > 0 then
    return require("snacks.explorer.actions").actions.confirm(picker, item, action)
  end
  picker:norm(function()
    api.nvim_set_current_win(picker.main)
    vim.cmd("normal! m'")
    if action.cmd == "split" or action.cmd == "vsplit" then vim.cmd[action.cmd]() end
    require("review.diff").open(file)
  end)
end

-- During snapshot reviews follow the checkout path instead of letting
-- Snacks try to expand review://HEAD/... as a separate directory tree.
local function snapshot_path(buf)
  local path = state.path(buf)
  if buf == state.landing and state.files[1] then path = state.files[1].path end
  if not path or vim.b[buf].review_base then return end
  local target = vim.fs.joinpath(state.root, path)
  if vim.fn.filereadable(target) == 1 then return target end
end

local function follow_snapshot(picker)
  if not picker or picker.closed then return end
  local target = snapshot_path(api.nvim_win_get_buf(picker.main))
  local item = picker:current()
  if target and (not item or item.file ~= target) then
    require("snacks.explorer.actions").update(picker, { target = target })
  end
end

function M.project(cwd, enter)
  local panel = panels[api.nvim_get_current_tabpage()]
  local width = panel and api.nvim_win_get_width(panel.win) or 40
  local restore = preserve_splits(panel and panel.win)
  if panel then M.changes(false) end
  local picker = project()
  if picker then
    if enter == false then return picker:find() end
    return picker:close()
  end
  if state.snapshot then
    -- Expand before the first scan, even while the initial blob is loading.
    local target = snapshot_path(api.nvim_get_current_buf())
    if target then require("snacks.explorer.tree"):open(target) end
  end
  picker = Snacks.picker.explorer({
    cwd = cwd, enter = enter, find = false, on_show = restore,
    prompt = "   ",
    layout = {
      layout = { width = width },
      config = function(layout)
        -- The winbar replaces the bordered title; keep the filter on one row.
        local input = layout.layout[1]
        input.border, input.title = "none", nil
      end,
    },
    config = function(opts) opts.actions.confirm = confirm end,
    follow_file = not state.snapshot,
  })
  picker.layout.root.opts.wo.winbar = decorations.tabs(1, #state.files)
  if state.snapshot then
    -- Use the same completion hook as Snacks' follow_file so the initial
    -- Git status refresh cannot reset the selection to the root.
    local explorer = require("snacks.picker.source.explorer").get_state(picker)
    explorer.on_find = function() follow_snapshot(picker) end
  end
  picker:find()
end

-- Switching views keeps focus in the tree or in the current code pane.
function M.toggle()
  local panel = panels[api.nvim_get_current_tabpage()]
  if panel then return M.project(panel.cwd, api.nvim_get_current_win() == panel.win) end
  local picker = project()
  M.changes(picker and picker:is_focused())
end

function M.click(id, _, button)
  if button ~= "l" then return end
  local active = panels[api.nvim_get_current_tabpage()] and 2 or 1
  if id ~= active then M.toggle() end
end

function M.setup(status)
  result = status
  api.nvim_create_autocmd({ "WinEnter", "BufEnter", "WinResized" }, {
    callback = function(ev)
      local panel = panels[api.nvim_get_current_tabpage()]
      if not panel then
        if state.snapshot and ev.event ~= "WinResized" and code(api.nvim_get_current_win()) then
          vim.schedule(function() follow_snapshot(project()) end)
        end
        return
      end
      if ev.event == "WinResized" then panel.tree:render()
      else follow(panel, api.nvim_get_current_win()) end
    end,
  })
end

return M
