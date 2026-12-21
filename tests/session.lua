local api = vim.api
local state = require("review")
local diff = require("codediff")
local case = vim.env.SCENARIO

local function await(label, condition)
  assert(vim.wait(15000, condition, 30), "timeout: " .. label .. " / " .. tostring(state.status))
end

local function diagnostics(buf)
  local found = {}
  for _, d in ipairs(vim.diagnostic.get(buf)) do found[tostring(d.code)] = true end
  return found
end

local function check()
  if case == "invalid" or case == "empty" then
    local message = case == "invalid" and "Unknown base" or "No committed changes"
    await(message, function() return state.status and state.status:find(message) end)
    assert(not diff.get_session())
    return
  end
  await("Vue diff", function()
    local s = diff.get_session()
    return s and s.modified.path == "src/Price.vue" and #s.changes > 0
  end)
  local s = diff.get_session()
  local buf = s.modified.bufnr
  local files = vim.tbl_map(function(f) return f.path end, diff.get_files())
  table.sort(files)
  assert(vim.deep_equal(files, { "src/Price.vue", "src/cart.ts", "src/money.ts" }), vim.inspect(files))
  assert(s.original.revision == vim.trim(vim.fn.system({ "git", "rev-parse", "main~1" })))
  assert(vim.treesitter.highlighter.active[s.original.bufnr])
  assert(vim.treesitter.highlighter.active[buf])
  vim.treesitter.get_parser(buf):parse(true)
  assert(vim.treesitter.get_captures_at_pos(buf, 3, 0)[1].lang == "typescript")
  assert(#vim.lsp.get_clients({ bufnr = s.original.bufnr }) == 0)
  local contents = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  if case == "snapshot" then
    assert(s.modified.revision == state.head and not contents:find("local work"))
    assert(#vim.lsp.get_clients() == 0)
    assert(state.source())
    assert(api.nvim_buf_get_lines(0, -2, -1, false)[1] == "// local work")
    return
  end
  assert(api.nvim_buf_get_name(buf) == "/workspace/src/Price.vue" and vim.bo[buf].buftype == "")
  if case == "live" then
    assert(contents:find("local work"))
    return
  end
  if case == "restricted" then
    assert(s.layout == "inline")
    assert(#vim.lsp.get_clients() == 0 and not package.loaded.lint)
    require("review.tools").typecheck(state)
    assert(not state.checking)
    return
  end
  assert(s.layout == "side-by-side" and s.original.winid ~= s.modified.winid)
  await("TS and ESLint diagnostics", function()
    local ds = diagnostics(buf)
    return ds["2345"] and ds["no-debugger"]
  end)
  assert(#vim.lsp.get_clients({ bufnr = buf, name = "vue_ls" }) == 1)
  local client = assert(vim.lsp.get_clients({ bufnr = buf, name = "vtsls" })[1])
  api.nvim_win_set_cursor(s.modified.winid, { 4, 16 })
  local params = vim.lsp.util.make_position_params(s.modified.winid, client.offset_encoding)
  local hover = client:request_sync("textDocument/hover", params, 5000, buf)
  assert(vim.inspect(hover.result):find("amount: number"))
  params.context = { includeDeclaration = true }
  local refs = client:request_sync("textDocument/references", params, 5000, buf)
  assert(vim.inspect(refs.result):find("cart.ts"))
  vim.fn.maparg("gd", "n", false, true).callback()
  await("cross-file definition", function() return api.nvim_buf_get_name(0) == "/workspace/src/money.ts" end)
  state.source()
  assert(api.nvim_get_current_buf() == buf and vim.deep_equal(api.nvim_win_get_cursor(0), { 4, 16 }))
  assert(diff.next_file())
  await("TypeScript buffer diagnostics", function()
    return api.nvim_buf_get_name(0) == "/workspace/src/cart.ts" and diagnostics(0)["2322"]
  end)
  require("review.tools").typecheck(state)
  await("project type check", function() return not state.checking end)
  local issues = vim.fn.getqflist()
  assert(#issues == 2 and issues[1].lnum == 4 and issues[2].lnum == 3, vim.inspect(issues))
  assert(issues[1].text:find("TS2345") and issues[2].text:find("TS2322"))
  api.nvim_win_set_cursor(0, { 2, 0 })
  vim.fn.maparg("<CR>", "n", false, true).callback()
  assert(api.nvim_buf_get_name(0) == "/workspace/src/cart.ts" and api.nvim_win_get_cursor(0)[1] == 3)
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
