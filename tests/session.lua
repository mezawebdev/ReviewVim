local api = vim.api
local state = require("review")
local inline = require("codediff.ui.inline")
local case = vim.env.SCENARIO

-- Headless Neovim has no UIEnter. Fire the same lazy.nvim startup event
-- that an attached terminal uses for LazyVim keymaps and autocmds.
api.nvim_create_autocmd("VimEnter", {
  once = true, callback = function() api.nvim_exec_autocmds("UIEnter", {}) end,
})

local function await(label, condition)
  assert(vim.wait(15000, condition, 30), "timeout: " .. label .. " / " .. tostring(state.status))
end

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

local function diagnostics(buf)
  local found = {}
  for _, d in ipairs(vim.diagnostic.get(buf)) do found[tostring(d.code)] = true end
  return found
end

local function assert_audit(buf)
  assert(vim.bo[buf].readonly and not vim.bo[buf].modifiable, api.nvim_buf_get_name(buf))
  local ok = pcall(api.nvim_buf_set_lines, buf, 0, 1, false, { "unexpected edit" })
  assert(not ok and not vim.bo[buf].modified, "review content accepted an edit")
end

local function marked(buf)
  return #api.nvim_buf_get_extmarks(buf, inline.ns_inline, 0, -1, {}) > 0
end

local function window(ft)
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if vim.bo[api.nvim_win_get_buf(win)].filetype == ft then return win end
  end
end

local function project()
  return Snacks.picker.get({ source = "explorer" })[1]
end

local function explorer_tabs(win)
  local bar = api.nvim_eval_statusline(vim.wo[win].winbar, { winid = win, use_winbar = true, highlights = true })
  assert(bar.str:find("All files") and bar.str:find("Changes (" .. #state.files .. ")", 1, true), bar.str)
  return bar.highlights[1].group, bar.highlights[2].group
end

local function splits()
  -- The Snacks sidebar has a real split plus floating input/list widgets.
  return #vim.tbl_filter(function(win)
    return api.nvim_win_get_config(win).relative == ""
  end, api.nvim_tabpage_list_wins(0))
end

local function highlight(path)
  local picker = assert(project())
  picker:focus("list")
  local target = state.root .. "/" .. path
  await("tree cursor on " .. path, function()
    if picker:is_active() then return false end
    for item, i in picker:iter() do
      if item.file == target then
        picker.list:view(i)
        return picker:current().file == target
      end
    end
  end)
end

local function select_project_file(path)
  highlight(path)
  press("<CR>")
end

-- Inspect the rendered names (not just the status badges), including the
-- active row where CodeDiff combines our foreground with a selection color.
local function filename_color(win, name)
  local buf = api.nvim_win_get_buf(win)
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    local row, col, detail = mark[2], mark[3], mark[4]
    if detail.hl_group and (lines[row + 1] or ""):sub(col + 1, col + #name) == name then
      return api.nvim_get_hl(0, { name = detail.hl_group, link = false }).fg
    end
  end
end

local function panes(buf)
  local tab, left = api.nvim_get_current_tabpage(), api.nvim_get_current_win()
  local sidebar = assert(project()).list.win.win
  local added, modified = filename_color(sidebar, "cart.ts"), filename_color(sidebar, "Price.vue")
  assert(added and modified and added ~= modified, "missing status colors on changed filenames")
  local unchanged = filename_color(sidebar, "package.json")
  assert(unchanged ~= added and unchanged ~= modified)
  api.nvim_win_set_cursor(left, { 4, 16 })
  press("<Space>|")
  local right = api.nvim_get_current_win()
  local width = api.nvim_win_get_width(left)
  assert(right ~= left and math.abs(width - api.nvim_win_get_width(right)) <= 1)
  local function intact()
    assert(api.nvim_get_current_tabpage() == tab and #api.nvim_list_tabpages() == 1)
    assert(api.nvim_get_current_win() == right and api.nvim_win_get_buf(left) == buf)
    assert(api.nvim_win_get_width(left) == width and api.nvim_win_get_width(right) >= width - 1)
    assert(vim.deep_equal(api.nvim_win_get_cursor(left), { 4, 16 }))
    assert(api.nvim_win_text_height(left, {}).fill == 1)
  end
  press("<Space>rs")
  assert(api.nvim_win_text_height(right, {}).fill == 0)
  intact()
  press("<Space>rs")
  assert(api.nvim_win_text_height(right, {}).fill == 1)
  press("<Tab>")
  await("new file highlighted", function() return state.path(0) == "src/cart.ts" and marked(0) end)
  assert(not vim.wo.diff and not vim.wo.scrollbind and vim.wo.wrap and vim.wo.winbar == "")
  intact()
  local cart = api.nvim_get_current_buf()
  assert_audit(cart)
  press("<C-h>")
  assert(api.nvim_get_current_win() == left)
  press("<C-l>")
  intact()
  press("<Space>-")
  local below = api.nvim_get_current_win()
  assert(below ~= right and api.nvim_win_get_position(below)[1] > api.nvim_win_get_position(right)[1])
  press("<C-k>")
  assert(api.nvim_get_current_win() == right)
  press("<C-j>")
  assert(api.nvim_get_current_win() == below)
  press("<Space>wd")
  assert(not api.nvim_win_is_valid(below))
  intact()
  select_project_file("package.json")
  await("untouched file opens in right split", function() return state.path(0) == "package.json" end)
  assert_audit(0)
  assert(not marked(0) and not vim.wo.diff)
  intact()
  press("<C-o>")
  assert(api.nvim_get_current_buf() == cart)
  select_project_file("src/money.ts")
  await("reviewed file opens in right split", function() return state.path(0) == "src/money.ts" and marked(0) end)
  intact()
  local money = api.nvim_get_current_buf()
  press("<Space>bb")
  assert(api.nvim_get_current_buf() == cart)
  press("<Space>bd")
  assert(not api.nvim_buf_is_loaded(cart) and api.nvim_get_current_buf() == money)
  intact()
  press("<Space>ff")
  await("file picker", function()
    local p = Snacks.picker.get({ source = "files" })[1]
    return p and #p:items() > 0 and vim.bo.filetype == "snacks_picker_input"
  end)
  local picker = Snacks.picker.get({ source = "files" })[1]
  picker.input:set("cart.ts")
  picker:find()
  await("filtered cart.ts", function() return #picker:items() == 1 end)
  press("<CR>")
  await("picker opens in right split", function() return state.path(0) == "src/cart.ts" and marked(0) end)
  intact()
  assert_audit(0)
  local active, inactive = explorer_tabs(project().layout.root.win)
  assert(active ~= inactive)
  press("<Space>rb")
  local changed = assert(window("codediff-explorer"))
  await("only changes sidebar remains", function() return not project() and splits() == 3 end)
  intact()
  local files_tab, changes_tab = explorer_tabs(changed)
  assert(files_tab == inactive and changes_tab == active)
  assert(not filename_color(changed, "package.json"))
  assert(filename_color(changed, "cart.ts") == added and filename_color(changed, "Price.vue") == modified)
  press("<Space>rb")
  await("toggle back from code without losing focus", function()
    return project() and project().shown and not window("codediff-explorer") and splits() == 3
  end)
  intact()
  press("<Space>re")
  await("focus changes tab", function()
    return api.nvim_get_current_win() == window("codediff-explorer") and splits() == 3
  end)
  press("t")
  await("switch to all files inside sidebar", function()
    return vim.bo.filetype == "snacks_picker_list" and filename_color(0, "cart.ts") == added
  end)
  assert(project().main == right and api.nvim_win_get_width(left) == width)
  press("t")
  await("switch to changes inside sidebar", function()
    return vim.bo.filetype == "codediff-explorer" and splits() == 3 and not project()
  end)
  press("j<CR>")
  await("changes-only tree targets right split", function() return state.path(0) == "src/money.ts" end)
  intact()
  press("<Space>e")
  await("full explorer replaces changed files", function()
    return not window("codediff-explorer") and vim.bo.filetype == "snacks_picker_list"
  end)
  await("clean Git checkout shows review colors in Snacks", function()
    return filename_color(0, "cart.ts") == added and filename_color(0, "Price.vue") == modified
  end)
  press("<Space>e")
  await("full explorer closes to right pane", function() return not project() and api.nvim_get_current_win() == right end)
  press("<Space>fe")
  await("reopen full explorer", function() return project() and vim.bo.filetype == "snacks_picker_list" end)
  press("<Tab>")
  await("Tab from full tree stays in review", function()
    return api.nvim_get_current_win() == right and state.path(0) == "src/Price.vue"
  end)
  press("<C-w>c")
  assert(api.nvim_get_current_win() == left and not api.nvim_win_is_valid(right))
  assert(vim.deep_equal(api.nvim_win_get_cursor(left), { 4, 16 }))
end

local function statusline()
  return api.nvim_eval_statusline(require("lualine").statusline(true), { maxwidth = vim.o.columns }).str
end

local function impact(semantic, local_source)
  local pinned = state.snapshot and not local_source
  api.nvim_win_set_cursor(0, { 4, 16 })
  press("<Space>rp")
  local row, text
  await("symbol Blast Radius results", function()
    if vim.bo.filetype ~= "review-impact" then return false end
    local lines = api.nvim_buf_get_lines(0, 0, -1, false)
    text = table.concat(lines, "\n")
    for i, line in ipairs(lines) do
      if line:find("src/cart.ts:4", 1, true) then row = i return true end
    end
  end)
  assert(vim.inspect(api.nvim_win_get_config(0).title):find("Blast Radius · ", 1, true))
  assert(text:find("src/money.ts", 1, true) and not vim.bo.modifiable, text)
  assert(not text:lower():find("%.md:"), text)
  if semantic then
    assert(text:find("Language server") and text:find("Definition") and text:find("Used by"), text)
  else
    assert(text:find("Whole-word search", 1, true), text)
    if pinned then
      assert(text:find(state.head:sub(1, 10)) and not text:find("scratch.ts"), text)
    else
      assert(text:find("Test file matches") and text:find("price.test.ts", 1, true), text)
    end
  end
  api.nvim_win_set_cursor(0, { row, 0 })
  press("<CR>")
  await("jump to reference", function() return state.path(0) == "src/cart.ts" and (local_source or marked(0)) end)
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 4, 21 }), vim.inspect(api.nvim_win_get_cursor(0)))
  assert((vim.bo.buftype == "nofile") == pinned)
  assert_audit(0)
  press("<C-o>")
  assert(state.path(0) == "src/Price.vue" and vim.fn.line(".") == 4)
end

local function terminal(dock)
  local editor = api.nvim_get_current_win()
  local shell = vim.o.shell
  vim.o.shell = "/bin/sh"
  local function geometry()
    local sizes = {}
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      if api.nvim_win_get_config(win).relative == "" then
        sizes[win] = { api.nvim_win_get_position(win), api.nvim_win_get_width(win), api.nvim_win_get_height(win) }
      end
    end
    return sizes
  end
  local buf
  for i = 1, 3 do
    if i == 2 then
      api.nvim_win_set_height(dock.activity.win, api.nvim_win_get_height(dock.activity.win) - 1)
    end
    local original = geometry()
    press("<Space>ft")
    await("terminal opened", function() return vim.bo.buftype == "terminal" end)
    assert(api.nvim_win_get_config(0).relative == "" and splits() == 5)
    assert(api.nvim_win_get_position(0)[1] > api.nvim_win_get_position(dock.activity.win)[1])
    buf = buf or api.nvim_get_current_buf()
    assert(buf == api.nvim_get_current_buf(), "terminal lost its shell")
    if i == 3 then
      vim.fn.chansend(vim.bo.channel, "exit\n")
    else
      Snacks.terminal(nil, { cwd = state.root })
    end
    await("terminal closed", function() return api.nvim_get_current_win() == editor end)
    assert(vim.wait(1000, function() return vim.deep_equal(original, geometry()) end, 20),
      vim.inspect({ before = original, after = geometry() }))
  end
  vim.o.shell = shell
end

local function dashboard()
  local layout = require("review.dashboard")
  local function contents(panel)
    return table.concat(api.nvim_buf_get_lines(panel.buf, 0, -1, false), "\n")
  end
  await("dashboard", function()
    return project() and project().shown and layout.current() and state.path(0) == "src/Price.vue"
      and contents(layout.current().impact):find("Imports in this file")
  end)
  local dock, win = layout.current(), api.nvim_get_current_win()
  local function geometry()
    local grid = vim.fn.winlayout()
    assert(splits() == 4 and grid[1] == "col" and grid[2][1][1] == "row" and grid[2][2][1] == "row", vim.inspect(grid))
    assert(grid[2][2][2][1][2] == dock.activity.win and grid[2][2][2][2][2] == dock.impact.win)
    assert(grid[2][1][2][2][2] == win and api.nvim_win_get_height(win) > api.nvim_win_get_height(dock.impact.win))
    local left = api.nvim_win_get_width(grid[2][1][2][1][2])
    assert(left == api.nvim_win_get_width(dock.activity.win), "Explorer and activity widths differ")
    assert(api.nvim_win_get_width(win) == api.nvim_win_get_width(dock.impact.win))
    assert(api.nvim_win_get_width(win) > left)
  end
  geometry()
  if case ~= "dashboard_snapshot" then terminal(dock) end
  -- Check the first paint independently of how fast Git runs on this machine.
  local draw, first = dock.impact.draw, {}
  dock.impact.draw = function(rows)
    draw(rows)
    local file = dock.impact.file
    if file and not first[file.path] then first[file.path] = contents(dock.impact) end
  end
  highlight("src/cart.ts")
  highlight("src/money.ts")
  local tree = api.nvim_get_current_win()
  local function showing(path)
    return state.path(api.nvim_win_get_buf(win)) == path and dock.impact.file and dock.impact.file.path == path
  end
  await("highlight previews file", function() return showing("src/money.ts") end)
  await("incoming references", function()
    local text = contents(dock.impact)
    return text:find("src/cart.ts:1", 1, true) and text:find("src/Price.vue:2", 1, true)
  end)
  assert(not contents(dock.impact):lower():find("%.md:"), contents(dock.impact))
  first["src/money.ts"] = nil
  geometry()
  assert(api.nvim_get_current_win() == tree and project():is_focused())
  local money = api.nvim_win_get_buf(win)
  assert_audit(money)
  assert(not vim.bo[money].buflisted, "a preview created a permanent tab")
  assert((vim.bo[money].buftype == "nofile") == state.snapshot)
  highlight("README.md")
  await("Markdown visible in editor but excluded from Blast Radius", function()
    return state.path(api.nvim_win_get_buf(win)) == "README.md" and not dock.impact.file
      and (state.snapshot and contents(dock.impact) == "" or contents(dock.impact):find("Markdown files are excluded"))
  end)
  highlight("package.json")
  await("unchanged preview with empty Blast Radius", function()
    return state.path(api.nvim_win_get_buf(win)) == "package.json" and not dock.impact.file
      and not dock.impact.prepared and contents(dock.impact) == "" and vim.wo[dock.impact.win].winbar == " Blast Radius"
  end)
  assert(not api.nvim_buf_is_valid(money) and api.nvim_get_current_win() == tree)
  highlight("src/cart.ts")
  await("preview change", function() return showing("src/cart.ts") and marked(api.nvim_win_get_buf(win)) end)
  assert(first["src/cart.ts"]:find("src/cart.ts:1", 1, true), "imports waited for Git")
  press("<CR>")
  await("enter editor", function() return api.nvim_get_current_win() == win and vim.bo.buflisted end)
  assert(state.path(0) == "src/cart.ts")
  press("<Space>re")
  await("changes layout", function() return not project() and vim.bo.filetype == "codediff-explorer" and splits() == 4 end)
  geometry()
  local row = vim.fn.search("money.ts", "cw")
  assert(row > 0, vim.inspect(api.nvim_buf_get_lines(0, 0, -1, false)))
  api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  await("changes preview", function() return showing("src/money.ts") and contents(dock.impact):find("src/cart.ts:1", 1, true) end)
  assert(vim.wo[dock.impact.win].winbar:find(" Blast Radius  ", 1, true))
  assert(first["src/money.ts"]:find("src/cart.ts:1", 1, true), "revisit lost cached references")
  dock.impact.draw = draw
  assert(vim.bo.filetype == "codediff-explorer")
  api.nvim_set_current_win(dock.impact.win)
  local original, results = api.nvim_win_get_buf(win), contents(dock.impact)
  local function peek(path, line)
    local selected = api.nvim_win_get_cursor(0)
    press("<CR>")
    local preview = api.nvim_get_current_win()
    local cfg = api.nvim_win_get_config(preview)
    assert(preview == dock.impact.preview and cfg.relative == "editor" and splits() == 4)
    assert(vim.inspect(cfg.title):find("Enter") and vim.inspect(cfg.title):find("Esc"))
    assert(vim.inspect(cfg.footer):find(path, 1, true))
    await("preview at reference", function()
      return vim.fn.line(".") == line and vim.fn.getline("."):find("money", 1, true)
    end)
    assert_audit(0)
    assert(not vim.bo.buflisted and vim.fn.expand("<cword>") == "money")
    assert(showing("src/money.ts") and api.nvim_win_get_buf(win) == original)
    assert(contents(dock.impact) == results and vim.deep_equal(api.nvim_win_get_cursor(dock.impact.win), selected))
    return selected
  end
  press("j")
  local saved
  if state.snapshot then
    saved = vim.fn.readfile("src/cart.ts")
    assert(vim.fn.writefile({ "// Different working copy" }, "src/cart.ts") == 0)
  end
  local selected = peek("src/cart.ts", 1)
  if saved then
    assert(vim.fn.writefile(saved, "src/cart.ts") == 0)
  else
    assert(vim.fn.writefile({ "import { price } from './src/money'" }, "widget.test.ts") == 0)
    await("watch during preview", function() return contents(dock.activity):find("widget.test.ts", 1, true) end)
    assert(api.nvim_get_current_win() == dock.impact.preview and contents(dock.impact) == results)
  end
  press("<Esc>")
  assert(api.nvim_get_current_win() == dock.impact.win and vim.deep_equal(api.nvim_win_get_cursor(0), selected))
  assert(contents(dock.impact) == results)
  press("k")
  peek("src/Price.vue", 2)
  press("<CR>")
  await("jump from dock", function() return api.nvim_get_current_win() == win and showing("src/Price.vue") end)
  assert(vim.fn.line(".") == 2 and vim.bo.buflisted)
  press("<C-o>")
  await("back to original review", function() return showing("src/money.ts") end)
  if not state.snapshot then
    await("deferred references", function() return contents(dock.impact):find("widget.test.ts", 1, true) end)
  end
  api.nvim_set_current_win(dock.impact.win)
  press("<CR>")
  press("<CR>")
  await("open reference immediately", function() return api.nvim_get_current_win() == win and showing("src/Price.vue") end)
  press("<Space>rb")
  await("project layout", function() return project() and project().shown and splits() == 4 end)
  geometry()
  if not state.snapshot then
    assert(vim.fn.writefile({ "import Price from './src/Price.vue'" }, "widget.test.ts") == 0)
    await("watch feed and Blast Radius", function()
      return contents(dock.activity):find("widget.test.ts", 1, true) and contents(dock.impact):find("widget.test.ts", 1, true)
    end)
    assert(api.nvim_get_current_win() == win)
    press("<Space>ra")
    assert(api.nvim_get_current_win() == dock.activity.win)
    press("<CR>")
    await("activity in editor", function() return api.nvim_get_current_win() == win and showing("widget.test.ts") end)
    assert(vim.fn.delete("widget.test.ts") == 0)
  end
  press("<Space>rd")
  assert(not layout.current() and splits() == 2)
  press("<Space>rd")
  dock = assert(layout.current())
  geometry()
  api.nvim_win_close(dock.activity.win, true)
  await("close pair", function() return not layout.current() and splits() == 2 end)
end

local function rain()
  await("rain fixture", function() return project() and project().shown and state.path(0) == "src/Price.vue" end)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local pos = api.nvim_win_get_cursor(win)
  local function frame(layer)
    local text = {}
    for _, mark in ipairs(api.nvim_buf_get_extmarks(0, -1, 0, -1, { details = true })) do
      for _, part in ipairs(mark[4].virt_text or {}) do
        if part[2] and part[2]:match(layer) then text[#text + 1] = part[1] end
      end
    end
    return table.concat(text, "\n")
  end
  local function position(group, needle)
    for _, mark in ipairs(api.nvim_buf_get_extmarks(0, -1, 0, -1, { details = true })) do
      for _, part in ipairs(mark[4].virt_text or {}) do
        if part[2] == group and part[1]:find(needle, 1, true) then
          return { mark[2], mark[4].virt_text_win_col }
        end
      end
    end
    error("Missing foreground text: " .. needle)
  end
  press("<Space>rm")
  local canvas = api.nvim_get_current_buf()
  assert(vim.bo.filetype == "review-rain" and not vim.bo.modifiable and splits() == 4)
  local first = frame("^Rain%d")
  assert(first:find("CODE RAIN") and frame("^RainFile") == "")
  await("moving streams", function() return first ~= frame("^Rain%d") end)
  local function check_colors()
    local ns = api.nvim_get_namespaces()["review.rain"]
    local function hl(namespace, name)
      return api.nvim_get_hl(namespace, { name = name, link = false })
    end
    assert(hl(ns, "Rain7Function").fg == hl(0, "Function").fg)
    assert(hl(ns, "Rain1Function").fg ~= hl(ns, "Rain7Function").fg)
    assert(hl(ns, "RainAdded").fg == hl(0, "Normal").fg)
    assert(hl(ns, "RainAdded").bg == hl(0, "CodeDiffLineInsert").bg)
    assert(hl(ns, "RainRemoved").bg == hl(0, "CodeDiffLineDelete").bg)
  end
  check_colors()
  await("function snippet", function() return frame("^RainIdleCode"):find("function price", 1, true) end)
  assert(frame("^RainIdleType"):match("SOURCE%s*$"))
  assert(frame("^RainIdleMeta"):find("matching file"))
  local anchor, streams = position("RainIdleFile", "src/money.ts"), frame("^Rain%d")
  vim.wait(720)
  assert(vim.deep_equal(anchor, position("RainIdleFile", "src/money.ts")))
  assert(streams ~= frame("^Rain%d"), "background stopped behind the discovery")
  press("]")
  await("connections", function() return frame("^RainIdleLink"):find("src/cart.ts", 1, true) end)
  assert(frame("^RainIdleType"):match("CONNECTIONS%s*$"))
  press("<Space>")
  local frozen = frame("^Rain")
  assert(frozen:find("PAUSED") and frame("^RainFocus"):find("src/money.ts", 1, true))
  vim.wait(230)
  assert(frame("^Rain") == frozen)
  press("<Tab>")
  assert(not frame("^RainFocus"):find("src/money.ts", 1, true))
  press("<CR>")
  await("inspect match", function() return api.nvim_get_current_buf() ~= canvas and vim.bo.readonly end)
  assert_audit(api.nvim_get_current_buf())
  assert(api.nvim_get_current_line():find("price", 1, true))
  press("<Esc>")
  assert(api.nvim_get_current_buf() == canvas and frame("^Rain"):find("PAUSED"))
  press("<Esc>]")
  await("past commit", function()
    return frame("^RainIdleNew"):find("Intl", 1, true) and frame("^RainIdleOld"):find("toFixed", 1, true)
  end)
  assert(frame("^RainIdleType"):find("HISTORY") and frame("^RainFile") == "")
  press("<CR>")
  await("historical preview", function() return vim.bo.readonly and api.nvim_get_current_line():find("Intl") end)
  press("<Esc><Esc>]")
  await("co-changes", function() return frame("^RainIdleLink"):find("×") end)
  assert(frame("^RainIdleType"):find("HOTSPOT") and frame("^RainIdleMeta"):find("2 changes"))
  if state.snapshot then
    assert(not state.on_scan and not first:find("LIVE"))
    vim.cmd.colorscheme("tokyonight-day")
    check_colors()
    press("q")
    assert(api.nvim_get_current_win() == win)
    return
  end
  assert(vim.uv.fs_realpath(vim.env.REVIEW_WRITER) == state.root)
  assert(state.on_scan and first:find("IDLE"))
  local function save(path, lines)
    assert(vim.fn.writefile(lines, path .. ".tmp") == 0)
    assert(vim.fn.rename(path .. ".tmp", path) == 0)
  end
  save("scratch.ts", { "price()", "const a = 42" })
  save("tsconfig.json", { "{}" })
  await("new hunks only", function()
    return frame("^RainAdded"):find("const a = 42", 1, true) and frame("^RainAdded"):find("{}", 1, true)
  end)
  assert(frame("^Rain"):find("LIVE") and frame("^RainIdleType") == "")
  assert(not frame("^RainAdded"):find("price()", 1, true))
  assert(frame("^RainFile"):find("scratch.ts:2", 1, true))
  local first_save = position("RainFile", "scratch.ts:2")
  local other_save = position("RainFile", "tsconfig.json:1")
  assert(not vim.deep_equal(first_save, other_save))
  press("<Space>")
  local before = frame("^Rain")
  local previous = state.by_path["scratch.ts"]
  save("scratch.ts", { "price()", "const a = 43" })
  await("save while paused", function() return state.by_path["scratch.ts"] ~= previous end)
  assert(frame("^Rain") == before)
  press("<Esc>")
  await("second save", function()
    return frame("^RainRemoved"):find("const a = 42", 1, true) and frame("^RainAdded"):find("const a = 43", 1, true)
  end)
  assert(vim.deep_equal(first_save, position("RainFile", "scratch.ts:2")))
  assert(vim.deep_equal(other_save, position("RainFile", "tsconfig.json:1")))
  -- An empty commit moves HEAD without changing the active diff.
  local commit = vim.system({ "git", "commit", "--allow-empty", "-qm", "Rain fixture" }, { cwd = state.root }):wait()
  assert(commit.code == 0, commit.stderr)
  await("commit ripple", function() return frame("^Rain4Normal"):find("HEAD  ", 1, true) end)
  assert(frame("^RainFile") == "")
  vim.o.columns = 48
  api.nvim_exec_autocmds("VimResized", {})
  await("rain resize", function() return api.nvim_win_get_width(0) == 48 end)
  press("<Esc>")
  assert(not state.on_scan and not state.on_head and not api.nvim_buf_is_valid(canvas))
  assert(splits() == 4 and api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf)
  assert(vim.deep_equal(api.nvim_win_get_cursor(win), pos))
  press("<Space>rm")
  assert(frame("^RainFile") == "")
  press("<Space>rm")
  assert(not state.on_scan and api.nvim_get_current_win() == win)
end

local function check()
  if case == "rain" or case == "rain_snapshot" then return rain() end
  if case:find("^dashboard") then return dashboard() end
  if case == "resize" then
    local dashboard = require("review.dashboard")
    await("small terminal startup", function() return dashboard.current() and project() and project().shown end)
    local function aligned()
      local left = api.nvim_win_get_width(project().layout.root.win)
      assert(splits() == 4 and left == api.nvim_win_get_width(dashboard.current().activity.win))
      assert(left < vim.o.columns / 2)
      return left
    end
    local small = aligned()
    vim.o.columns = 145
    api.nvim_exec_autocmds("VimResized", {})
    assert(aligned() > small)
    vim.o.columns = 50
    api.nvim_exec_autocmds("VimResized", {})
    assert(aligned() < small)
    press("<Space>rd")
    api.nvim_exec_autocmds("VimResized", {})
    assert(not dashboard.current() and splits() == 2)
    press("<Space>rd")
    aligned()
    return
  end
  if case == "local_label" then
    await("same-branch review", function() return state.path(0) == "example.txt" and marked(0) end)
    assert(statusline():find("trunk (local) → trunk", 1, true), statusline())
    local sections = {}
    local comparison = vim.tbl_extend("force", state, { remote = true })
    require("review.ui").statusline(comparison, sections)
    assert(sections.lualine_b[1]() == "trunk → trunk")
    comparison.remote, comparison.snapshot = false, true
    assert(sections.lualine_b[1]() == "trunk → trunk")
    comparison.snapshot, comparison.base = false, "origin/trunk"
    assert(sections.lualine_b[1]() == "trunk → origin/trunk")
    assert(vim.fn.writefile({ "Existing file" }, "example.txt") == 0)
    await("local changes reverted", function() return #state.files == 0 end)
    local panel = require("review.dashboard").current().impact
    assert(not panel.file and vim.deep_equal(api.nvim_buf_get_lines(panel.buf, 0, -1, false), { "" }))
    assert(statusline():find("trunk → trunk", 1, true) and not statusline():find("(local)", 1, true), statusline())
    return
  end
  if case == "linked" then
    await("detached worktree", function() return project() and project().shown end)
    select_project_file("README.md")
    assert(state.linked and state.project == "browse" and state.repository == vim.uv.fs_realpath(vim.env.REVIEW_REPO))
    assert(state.branch == state.head:sub(1, 10))
    local line = statusline()
    assert(line:find("WT: " .. vim.fs.basename(state.root), 1, true) and line:find(state.branch .. " → HEAD"), line)
    vim.o.columns = 155
    assert(statusline():find("browse · WT: pricing", 1, true), statusline())
    press("<Space>rh")
    await("full paths", function()
      for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
        local content = table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(w), 0, -1, false))
        if content:find(state.root, 1, true) and content:find(state.repository, 1, true) then return true end
      end
    end)
    return
  end
  if case == "browse" or case == "unborn" then
    await("focused project on narrow screen", function()
      return project() and project().shown and vim.bo.filetype == "snacks_picker_list"
    end)
    assert(require("review.dashboard").current() and splits() == 4)
    assert(vim.o.columns == 80 and #state.files == 0 and state.branch == "trunk")
    local explorer = api.nvim_get_current_win()
    press("<Space>rm")
    assert(vim.bo.filetype == "review-rain")
    press("q")
    assert(api.nvim_get_current_win() == explorer and not state.on_scan)
    select_project_file("README.md")
    assert(state.path(0) == "README.md" and vim.fn.getline(1) == "Project overview" and not marked(0))
    assert_audit(0)
    if case == "unborn" then
      assert(not state.head and state.watch)
      assert(vim.uv.fs_realpath(vim.env.REVIEW_WRITER) == state.root)
      assert(vim.system({ "git", "add", "." }):wait().code == 0)
      assert(vim.system({ "git", "commit", "-qm", "initial" }):wait().code == 0)
      await("start watching after first commit", function() return state.head and state.head == state.ancestor end)
      select_project_file("example.txt")
      assert(vim.fn.writefile({ "new content" }, "example.txt") == 0)
      await("first edit after initial commit", function() return state.by_path["example.txt"] and marked(0) end)
      assert(vim.fn.writefile({ "Existing file" }, "example.txt") == 0)
      await("revert after initial commit", function() return #state.files == 0 and not marked(0) end)
      return
    end
    local line = statusline()
    assert(line:find("REVIEW") and line:find("trunk → HEAD") and line:find("browse"), line)
    assert(not state.linked and not line:find("WATCH") and not line:find("AUDIT"), line)
    press("v")
    assert(statusline():find("VISUAL"), statusline())
    press("<Esc>")
    press("<Space>rd")
    assert(splits() == 2)
    press("<Space>rd")
    assert(require("review.dashboard").current() and splits() == 4)
    assert(state.watch and state.base == "HEAD" and state.ancestor == state.head)
    assert(vim.uv.fs_realpath(vim.env.REVIEW_WRITER) == state.root)
    local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
    assert(vim.fn.writefile({ "Changed by agent" }, "example.txt") == 0)
    await("first change while browsing", function() return state.by_path["example.txt"] ~= nil end)
    assert(api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf and not marked(0))
    press("<Tab>")
    await("open first change", function() return state.path(0) == "example.txt" and marked(0) end)
    assert_audit(0)
    return
  end
  if case == "invalid" or case == "empty" then
    local message = case == "invalid" and "Unknown base" or "No committed changes"
    await(message, function() return state.status and state.status:find(message) end)
    assert(#state.files == 0)
    if case == "empty" then
      await("project tree without changes", function() return project() and project():is_focused() end)
      press("t")
      await("empty changes tab", function()
        return vim.bo.filetype == "codediff-explorer" and vim.fn.getline(1):find("No changed files")
      end)
      press("t")
      await("restore empty review's full tree", function() return project() and project().shown end)
      select_project_file("package.json")
      assert(state.path(0) == "package.json" and not marked(0))
      assert_audit(0)
    end
    return
  end
  await("Vue diff", function()
    if state.path(0) ~= "src/Price.vue" then return false end
    if case == "restricted" then return vim.wo.diff end
    return marked(0)
  end)
  local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
  await("default full tree follows the first change", function()
    local picker = project()
    local item = picker and picker:current()
    return picker and picker.shown and not picker:is_active() and item and item.file == state.root .. "/src/Price.vue"
  end)
  assert(not window("codediff-explorer") and api.nvim_get_current_win() == win)
  local seen = {}
  for item in project():iter() do
    assert(not seen[item.file], "duplicate tree entry: " .. item.file)
    seen[item.file] = true
  end
  assert(seen[state.root .. "/package.json"] and seen[state.root .. "/src/cart.ts"] and not seen[state.root .. "/.git"])
  assert_audit(buf)
  assert(not pcall(require, "checkout_probe"), "loaded Lua from the reviewed checkout")
  assert(not vim.g.checkout_config and not vim.o.exrc and not vim.o.modeline)
  assert(not vim.g.autoformat and not vim.o.autowrite)
  for _, key in ipairs({ "<C-s>", "<leader>ghs", "<leader>ghr", "<leader>cf" }) do
    assert(vim.fn.maparg(key, "n") == "", "editing action enabled: " .. key)
  end
  if case == "trusted" or case == "restricted" then
    assert(vim.g.colors_name:find("catppuccin", 1, true) and vim.go.wrap)
    assert(vim.g.custom_events == 1 and vim.g.custom_plugin)
    press("<Space>rh")
    assert(vim.g.custom_key == 1, "user keymap should win over the default")
  else
    assert(not vim.g.custom_events and not vim.g.custom_plugin and not vim.go.wrap)
    assert(vim.g.colors_name:find("tokyonight", 1, true))
  end
  local target = vim.fn.tempname()
  assert(not vim.o.write and not pcall(vim.cmd, "write! " .. vim.fn.fnameescape(target)))
  assert(vim.fn.filereadable(target) == 0)
  local files = vim.tbl_map(function(f) return f.path end, state.files)
  table.sort(files)
  assert(vim.deep_equal(files, { "src/Price.vue", "src/cart.ts", "src/money.ts" }), vim.inspect(files))
  assert(state.ancestor == vim.trim(vim.fn.system({ "git", "rev-parse", "main~1" })))
  assert(vim.treesitter.highlighter.active[buf])
  vim.treesitter.get_parser(buf):parse(true)
  assert(vim.treesitter.get_captures_at_pos(buf, 3, 0)[1].lang == "typescript")
  if case == "restricted" then
    assert(vim.wo.diff and splits() == 3)
    press("<C-h>")
    assert(vim.wo.diff and vim.b.review_base and not vim.bo.buflisted)
    assert_audit(0)
    assert(vim.treesitter.highlighter.active[api.nvim_get_current_buf()])
    assert(#vim.lsp.get_clients({ bufnr = 0 }) == 0)
    assert(vim.fn.getline(4) == "const total = price(12)")
    api.nvim_win_set_cursor(0, { 4, 16 })
    press("<Space>rp")
    await("base Blast Radius", function()
      return vim.bo.filetype == "review-impact" and vim.fn.getline(1):find(state.ancestor:sub(1, 10))
    end)
    local results = table.concat(api.nvim_buf_get_lines(0, 0, -1, false))
    assert(results:find("src/money.ts", 1, true) and not results:find("cart.ts", 1, true), results)
    press("q")
    press("<C-l>")
    press("<Space>|")
    assert(not vim.wo.diff and not vim.wo.scrollbind and vim.wo.wrap)
    press("<Space>wd")
    assert(api.nvim_get_current_win() == win and vim.wo.diff)
  else
    assert(not vim.wo.diff and splits() == 4 and api.nvim_win_text_height(win, {}).fill == 1)
  end
  local contents = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  if case == "snapshot" then
    assert(state.snapshot and vim.bo.buftype == "nofile" and not contents:find("local work"))
    assert(#vim.lsp.get_clients() == 0)
    press("<Space>rs")
    assert_audit(0)
    assert(api.nvim_buf_get_lines(0, -2, -1, false)[1] == "// local work")
    impact(false, true)
    press("<Space>rs")
    assert(api.nvim_get_current_buf() == buf and api.nvim_get_current_win() == win)
    select_project_file("package.json")
    assert(state.path(0) == "package.json" and not marked(0))
    select_project_file("src/Price.vue")
    await("tree reopens committed diff, not dirty worktree", function()
      return api.nvim_get_current_buf() == buf and marked(0)
    end)
    impact(false)
    return
  end
  assert(api.nvim_buf_get_name(buf) == state.root .. "/src/Price.vue" and vim.bo[buf].buftype == "")
  if case == "live" then
    assert(contents:find("local work"))
    impact(false)
    assert(not vim.lsp.is_enabled("vtsls") and not package.loaded.lint, "unexpected project tools without preset")
    assert(vim.fn.maparg("<leader>rl", "n") == "")
    return
  end
  if case == "restricted" then
    assert(not vim.lsp.is_enabled("vtsls") and #vim.lsp.get_clients() == 0 and not package.loaded.lint)
    assert(vim.fn.maparg("<leader>rt", "n") == "" and vim.fn.maparg("<leader>rl", "n") == "")
    require("review.tools").typecheck(state)
    assert(not state.checking)
    press("<Tab>")
    await("new-file comparison", function()
      return state.path(0) == "src/cart.ts" and vim.wo.diff and vim.fn.diff_filler(1) == 0
    end)
    press("<Tab>")
    await("uncached base follows selection", function()
      local left = vim.fn.win_getid(vim.fn.winnr("h"))
      return state.path(0) == "src/money.ts" and vim.wo.diff
        and api.nvim_buf_get_lines(api.nvim_win_get_buf(left), 1, 2, false)[1] == "  return '$' + amount.toFixed(2)"
        and api.nvim_win_text_height(left, {}).fill == 3
    end)
    press("<Tab>")
    await("restored comparison", function()
      return api.nvim_get_current_buf() == buf and vim.wo.diff and vim.fn.diff_filler(1) == 0
    end)
    press("<Space>ri")
    await("inline render", function() return not vim.wo.diff and api.nvim_win_text_height(win, {}).fill == 1 end)
    assert(api.nvim_get_current_win() == win and vim.wo.wrap)
    assert_audit(0)
    panes(buf)
    local cursor = api.nvim_win_get_cursor(0)
    press("<Space>gd")
    await("review hunk picker", function()
      local picker = Snacks.picker.get({ source = "git_diff" })[1]
      return picker and #picker:items() == 3 and vim.bo.filetype == "snacks_picker_input"
    end)
    assert(vim.bo.modifiable, "picker input is locked")
    press("<Esc>")
    await("cancel back to review", function()
      return api.nvim_get_current_win() == win
    end)
    assert(vim.deep_equal(api.nvim_win_get_cursor(0), cursor))
    press("<Space>rs")
    assert(api.nvim_win_text_height(win, {}).fill == 0 and vim.wo.wrap)
    assert_audit(0)
    await("Git index", function() return (vim.b.gitsigns_status_dict or {}).added ~= nil end)
    press("<Space>ghd")
    await("Git index diff", function()
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        local b = api.nvim_win_get_buf(win)
        if vim.startswith(api.nvim_buf_get_name(b), "gitsigns://") then
          assert_audit(b)
          return true
        end
      end
    end)
    return
  end
  await("TS and ESLint diagnostics", function()
    local ds = diagnostics(buf)
    return ds["2345"] and ds["no-debugger"]
  end)
  assert(#vim.lsp.get_clients({ bufnr = buf, name = "vue_ls" }) == 1)
  local client = assert(vim.lsp.get_clients({ bufnr = buf, name = "vtsls" })[1])
  api.nvim_win_set_cursor(win, { 4, 16 })
  local params = vim.lsp.util.make_position_params(win, client.offset_encoding)
  local hover = client:request_sync("textDocument/hover", params, 5000, buf)
  assert(vim.inspect(hover.result):find("amount: number"))
  params.context = { includeDeclaration = true }
  local refs = client:request_sync("textDocument/references", params, 5000, buf)
  assert(vim.inspect(refs.result):find("cart.ts"))
  impact(true)
  vim.fn.maparg("gd", "n", false, true).callback()
  await("cross-file definition", function() return api.nvim_buf_get_name(0) == state.root .. "/src/money.ts" and marked(0) end)
  assert(api.nvim_get_current_win() == win)
  assert_audit(0)
  press("<C-o>")
  assert(api.nvim_get_current_buf() == buf and vim.deep_equal(api.nvim_win_get_cursor(0), { 4, 16 }))
  press("<Tab>")
  await("TypeScript buffer diagnostics", function()
    return api.nvim_buf_get_name(0) == state.root .. "/src/cart.ts" and diagnostics(0)["2322"]
  end)
  press("<Space>rt")
  await("project type check", function() return not state.checking end)
  local issues = vim.fn.getqflist()
  -- TypeScript's path sort depends on filesystem case sensitivity.
  assert(#issues == 2, vim.inspect(issues))
  local cart = issues[1].text:find("TS2322") and 1 or 2
  local price = issues[3 - cart]
  assert(price.lnum == 4 and price.bufnr == buf and price.text:find("TS2345"))
  assert(issues[cart].lnum == 3 and issues[cart].text:find("TS2322"))
  api.nvim_win_set_cursor(0, { cart, 0 })
  press("<CR>")
  assert(api.nvim_get_current_win() == win)
  assert(api.nvim_buf_get_name(0) == state.root .. "/src/cart.ts" and api.nvim_win_get_cursor(0)[1] == 3)
  assert_audit(0)
end

vim.schedule(function()
  local ok, err = xpcall(check, debug.traceback)
  if not ok or vim.v.errmsg ~= "" then
    print("FAIL", case, err, vim.v.errmsg, vim.inspect(vim.diagnostic.get()))
    vim.cmd("cquit 1")
  end
  print("PASS", case)
  vim.cmd("qa!")
end)
