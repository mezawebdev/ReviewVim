-- A one-hop view of the symbol under the cursor. Only an attached, trusted
-- language server can establish references. Keep text matches clearly labeled.
local api = vim.api
local M = {}
local limit, cache_size = 200, 16

local function markdown(path)
  return path and path:lower():sub(-3) == ".md"
end

local function is_test(path)
  local lower = "/" .. path:lower()
  return lower:find("/tests?/") or lower:find("/specs?/") or lower:find("/__tests__/")
    or lower:find("[._]test%.") or lower:find("%.spec%.") or lower:find("/test_")
end

local function render(panel, results, source, truncated, timed_out, file)
  local groups, seen, files = { {}, {}, {}, {} }, {}, {}
  local labels = { "Definition", "Used by", "Tests", "Calls" }
  if source then labels[2], labels[3] = "Text matches", "Test file matches" end
  if file then labels[2], labels[4] = "Possible references", "Imports in this file" end
  for _, hit in ipairs(results) do
    local key = hit.path .. ":" .. hit.line .. ":" .. hit.col
    local group = hit.group or (is_test(hit.path) and 3 or 2)
    if not seen[key] then
      seen[key] = true
      if not file or hit.path ~= file.path then files[hit.path] = true end
      table.insert(groups[group], hit)
    end
  end
  local count = vim.tbl_count(files)
  local unit = count == 1 and "file" or "files"
  if file then unit = "other " .. unit end
  local header = ("  %d %s · %s"):format(count, unit, source or "Language server")
  local pending = file and not source
  if pending then header = "  Finding references…" end
  local rows = { { text = header, hl = "Comment" } }
  if timed_out then
    rows[#rows + 1] = { text = "  Partial results · language server timed out", hl = "WarningMsg" }
  elseif truncated then
    rows[#rows + 1] = { text = "  Partial results · search limit reached", hl = "WarningMsg" }
  end
  for index, group in ipairs(groups) do
    if #group > 0 then
      table.sort(group, function(a, b)
        if a.path ~= b.path then return a.path < b.path end
        if a.line ~= b.line then return a.line < b.line end
        return a.col < b.col
      end)
      rows[#rows + 1] = { text = ("  %s  %d"):format(labels[index], #group), hl = "Title" }
      for i, hit in ipairs(group) do
        local label = ("  %s %s:%d  "):format(i == #group and "└─" or "├─", hit.path, hit.line)
        hit.snippet = vim.fn.strcharpart(vim.trim(hit.snippet), 0, 120)
        hit.text = label .. hit.snippet
        hit.hl, hit.prefix = "Directory", #label
        rows[#rows + 1] = hit
      end
    end
  end
  if not pending and #results == 0 then rows[#rows + 1] = { text = "  No matches in the project.", hl = "Comment" } end
  panel.draw(rows)
  return rows
end

-- Import rows point at the declaration itself. Resolving arbitrary aliases
-- or package names would require loading project-specific tooling.
local function imports(buf, path)
  local rows = {}
  for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, math.min(2000, api.nvim_buf_line_count(buf)), false)) do
    if line:find("^%s*import%f[%W]") or line:find("^%s*from%s+.-%s+import")
      or line:find("require%s*%(?%s*['\"]") or line:find("^%s*#%s*include")
      or line:find("^%s*export%s+.-%s+from%s") or line:find("^%s*use%s+") then
      rows[#rows + 1] = { path = path, line = i, col = 0, snippet = line, group = 4 }
      if #rows == 50 then break end
    end
  end
  return rows
end

local function search(panel, state, symbol, revision, file, recent)
  local cmd = { "git", "grep", "--no-color", "--no-textconv", "-I", "-n", "-z", "--column", "-F", "-w" }
  if not revision then vim.list_extend(cmd, { "--untracked", "--exclude-standard" }) end
  vim.list_extend(cmd, { "-e", symbol })
  if revision then cmd[#cmd + 1] = revision end
  -- Exclude documentation before applying the byte and result limits.
  vim.list_extend(cmd, { "--", ":(exclude,icase)*.md" })
  local chunks, size, truncated = {}, 0, false
  local cancelled = false
  local function finish(res)
    if cancelled or not panel.valid() or (file and panel.file ~= file) then return end
    if file then file.cancel, file.ready = nil, nil end
    if res.code > 1 and not truncated then
      return panel.draw({ { text = "  Search failed: " .. vim.trim(res.stderr), hl = "ErrorMsg" } })
    end
    local results = {}
    for path, line, col, snippet in table.concat(chunks):gmatch("([^%z]+)%z(%d+)%z(%d+)%z([^\n]*)\n") do
      if #results == limit then truncated = true break end
      if revision then path = path:sub(#revision + 2) end
      if not file or file.path ~= path then
        results[#results + 1] = { path = path, line = tonumber(line), col = tonumber(col) - 1,
          match = symbol, snippet = snippet }
      end
    end
    local scope = revision and revision:sub(1, 10) or "working tree"
    if file then
      vim.list_extend(results, file.imports)
      local rows = render(panel, results, "name matches · " .. scope, truncated, false, file)
      if recent then
        table.insert(recent, 1, { path = file.path, revision = revision, rows = rows })
        recent[cache_size + 1] = nil
      end
    else
      render(panel, results, "Whole-word search · " .. scope .. " · approximate matches", truncated)
    end
  end
  local job
  job = vim.system(cmd, {
    cwd = state.root,
    stdout = function(_, data)
      if not data or truncated then return end
      size = size + #data
      chunks[#chunks + 1] = data
      if size > 1024 * 1024 then
        truncated = true
        job:kill(15)
      end
    end,
  }, vim.schedule_wrap(function(res)
    -- A snapshot may still be loading. Only paint once its buffer is visible.
    if file and panel.prepared == file then
      file.ready = function() finish(res) end
    else
      finish(res)
    end
  end))
  local function cancel()
    cancelled = true
    if not job:is_closing() then job:kill(15) end
  end
  if file then return cancel end
  api.nvim_create_autocmd("BufWipeout", { buffer = panel.buf, once = true, callback = cancel })
end

local function revision_for(state, path, virtual)
  local entry = state.by_path[path]
  if entry and entry.status == "D" then return state.ancestor end
  if virtual and state.snapshot then return state.head end
end

local function start(panel, state, path, revision)
  local file = { path = path, revision = revision }
  local recent
  -- Working-tree searches include untracked files. Only reuse them when
  -- the watcher covers those files too. Pinned revisions are immutable.
  if revision or state.untracked then
    panel.recent = panel.recent or {}
    recent = panel.recent
    for i, cached in ipairs(recent) do
      if cached.path == path and cached.revision == revision then
        table.insert(recent, 1, table.remove(recent, i))
        file.rows = cached.rows
        return file
      end
    end
  end
  local name = vim.fs.basename(path)
  local stem = name:gsub("%.[^.]+$", "")
  if #stem < 3 or stem == "index" or stem == "init" then stem = name end
  file.cancel = search(panel, state, stem, revision, file, recent)
  return file
end

local function discard(panel)
  if panel.prepared and panel.prepared.cancel then panel.prepared.cancel() end
  panel.prepared = nil
end

function M.invalidate(panel)
  discard(panel)
  panel.recent = nil
  if panel.file and panel.file.cancel then
    panel.file.cancel()
    panel.file.cancel = nil
  end
end

function M.prepare(panel, state, path)
  discard(panel)
  if not state.by_path[path] or markdown(path) then return end
  panel.prepared = start(panel, state, path, revision_for(state, path, state.by_path[path]))
end

function M.file(panel, state, buf)
  if panel.file and panel.file.cancel then panel.file.cancel() end
  panel.file = nil
  local path = state.path(buf)
  if not state.by_path[path] or markdown(path) then
    discard(panel)
    vim.wo[panel.win].winbar = " Blast Radius"
    if not state.by_path[path] then return panel.draw({}) end
    return panel.draw({ { text = "  Markdown files are excluded from Blast Radius.", hl = "Comment" } })
  end
  local revision = revision_for(state, path, vim.b[buf].review_path)
  local file = panel.prepared
  if not file or file.path ~= path or file.revision ~= revision then
    discard(panel)
    file = start(panel, state, path, revision)
  end
  panel.file, panel.prepared = file, nil
  vim.wo[panel.win].winbar = " Blast Radius  %#Comment#" .. vim.fs.basename(path):gsub("%%", "%%%%"):gsub("%c", " ")
  if file.rows then return panel.draw(file.rows) end
  file.imports = imports(buf, path)
  if file.ready then return file.ready() end
  render(panel, file.imports, nil, false, false, file)
end

local function semantic(panel, state, origin, clients, symbol)
  local results, pending, cancels = {}, 0, {}
  local finished, truncated, references = false, false, false
  local function finish()
    if finished then return end
    finished = true
    for _, cancel in ipairs(cancels) do cancel() end
    if not panel.valid() then return end
    if not references then return search(panel, state, symbol) end
    -- Prefer definition labels when a server also includes them in references.
    table.sort(results, function(a, b) return (a.group or 2) < (b.group or 2) end)
    render(panel, results, nil, truncated, pending > 0)
  end
  local function request(client, method, params, receive)
    pending = pending + 1
    local ok, id = client:request(method, params, function(err, result)
      if finished then return end
      if not err and result then receive(result) end
      pending = pending - 1
      if pending == 0 then finish() end
    end, origin.buf)
    if ok then
      cancels[#cancels + 1] = function()
        if client.requests[id] then client:cancel_request(id) end
      end
    else
      pending = pending - 1
    end
  end
  for _, client in ipairs(clients) do
    local function collect(locations, group)
      local local_hits = {}
      for _, loc in ipairs(locations) do
        local uri = loc.uri or loc.targetUri
        local path = uri and vim.startswith(uri, "file:") and vim.fs.relpath(state.root, vim.uri_to_fname(uri))
        if path and not markdown(path) then
          if #local_hits >= limit then truncated = true break end
          local_hits[#local_hits + 1] = loc
        end
      end
      for _, item in ipairs(vim.lsp.util.locations_to_items(local_hits, client.offset_encoding)) do
        results[#results + 1] = { path = vim.fs.relpath(state.root, item.filename), line = item.lnum,
          col = item.col - 1, snippet = item.text or "", group = group }
      end
    end
    local params = vim.lsp.util.make_position_params(origin.win, client.offset_encoding)
    local refs = vim.deepcopy(params)
    refs.context = { includeDeclaration = false }
    request(client, "textDocument/references", refs, function(items)
      references = true
      collect(items)
    end)
    if client:supports_method("textDocument/definition", origin.buf) then
      request(client, "textDocument/definition", params, function(items)
        collect(items.uri and { items } or items, 1)
      end)
    end
    if client:supports_method("textDocument/prepareCallHierarchy", origin.buf) then
      request(client, "textDocument/prepareCallHierarchy", params, function(items)
        if not items[1] then return end
        request(client, "callHierarchy/outgoingCalls", { item = items[1] }, function(calls)
          local locations = {}
          for _, call in ipairs(calls) do
            locations[#locations + 1] = { uri = call.to.uri, range = call.to.selectionRange }
          end
          collect(locations, 4)
        end)
      end)
    end
  end
  if pending == 0 then return finish() end
  api.nvim_create_autocmd("BufWipeout", { buffer = panel.buf, once = true, callback = function()
    if not finished then
      finished = true
      for _, cancel in ipairs(cancels) do cancel() end
    end
  end })
  vim.defer_fn(finish, 5000)
end

function M.open(state)
  local path = state.path(0)
  if not state.by_path[path] and not vim.b.review_base then return end
  if markdown(path) then return vim.notify("Markdown files are excluded from Blast Radius.") end
  local symbol = vim.fn.expand("<cword>")
  if not path or not symbol:find("[%w_\128-\255]") then
    return vim.notify("Place the cursor on a symbol in the project")
  end
  local origin = { buf = api.nvim_get_current_buf(), win = api.nvim_get_current_win() }
  local revision = vim.b.review_base and state.ancestor or (vim.b.review_path and state.snapshot and state.head or nil)
  local panel = require("review.panel").open("Blast Radius · " .. symbol, "review-impact", function(hit)
    require("review.diff").location(hit.path, { hit.line, hit.col }, revision)
  end)
  panel.draw({ { text = "  Finding uses of " .. symbol .. "…", hl = "Comment" } })
  if state.trusted and not revision then
    local clients = vim.lsp.get_clients({ bufnr = origin.buf, method = "textDocument/references" })
    if #clients > 0 then return semantic(panel, state, origin, clients, symbol) end
  end
  search(panel, state, symbol, revision)
end

return M
