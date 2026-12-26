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

local function select_project_file(path)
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

local function check()
  if case == "invalid" or case == "empty" then
    local message = case == "invalid" and "Unknown base" or "No committed changes"
    await(message, function() return state.status and state.status:find(message) end)
    assert(#state.files == 0)
    if case == "empty" then
      await("project tree without changes", function() return project() and project().shown end)
      press("<C-h>t")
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
    press("<C-l>")
    press("<Space>|")
    assert(not vim.wo.diff and not vim.wo.scrollbind and vim.wo.wrap)
    press("<Space>wd")
    assert(api.nvim_get_current_win() == win and vim.wo.diff)
  else
    assert(not vim.wo.diff and splits() == 2 and api.nvim_win_text_height(win, {}).fill == 1)
  end
  local contents = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  if case == "snapshot" then
    assert(state.snapshot and vim.bo.buftype == "nofile" and not contents:find("local work"))
    assert(#vim.lsp.get_clients() == 0)
    press("<Space>rs")
    assert_audit(0)
    assert(api.nvim_buf_get_lines(0, -2, -1, false)[1] == "// local work")
    press("<Space>rs")
    assert(api.nvim_get_current_buf() == buf and api.nvim_get_current_win() == win)
    select_project_file("package.json")
    assert(state.path(0) == "package.json" and not marked(0))
    select_project_file("src/Price.vue")
    await("tree reopens committed diff, not dirty worktree", function()
      return api.nvim_get_current_buf() == buf and marked(0)
    end)
    return
  end
  assert(api.nvim_buf_get_name(buf) == state.root .. "/src/Price.vue" and vim.bo[buf].buftype == "")
  if case == "live" then
    assert(contents:find("local work"))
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
