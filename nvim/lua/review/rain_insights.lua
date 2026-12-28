-- Sample the project outside the frame loop. All Git reads share the rain
-- feed's byte, time and lifetime limits. A snapshot never queries local text.
local M = {}
local extensions = {
  "lua", "go", "rs", "py", "js", "ts", "jsx", "tsx", "vue", "c", "h", "cpp", "java", "cs", "rb",
  "php", "swift", "kt", "sh", "css", "html", "sql", "ex", "zig", "dart", "vim", "svelte", "scala", "r",
}
local function age(timestamp)
  local seconds = math.max(0, os.time() - timestamp)
  for _, unit in ipairs({ { 86400, "d" }, { 3600, "h" }, { 60, "m" } }) do
    if seconds >= unit[1] then return math.floor(seconds / unit[1]) .. unit[2] .. " ago" end
  end
  return "just now"
end

local function count(n, noun)
  return n .. " " .. noun .. (n == 1 and "" or "s")
end

local function target(path, line, revision)
  return { path = path, line = line or 1, revision = revision, col = 0, match = "" }
end

local function grep(git, rev, pattern, paths, done)
  local cmd = { "git", "grep", "--no-color", "--no-textconv", "--threads=1", "-I", "-n", "-z" }
  if not rev then vim.list_extend(cmd, { "--untracked", "--exclude-standard" }) end
  vim.list_extend(cmd, pattern)
  if rev then table.insert(cmd, rev) end
  table.insert(cmd, "--")
  git(vim.list_extend(cmd, paths), function(text, ok)
    -- A byte cap may split the last record, even in a minified line.
    -- Stop at the first incomplete record instead of rescanning its suffix.
    local hits, offset = {}, 1
    while offset <= #text do
      local _, last, path, line, code = text:find("^([^%z]+)%z(%d+)%z([^\n]*)\n", offset)
      if not last then break end
      offset = last + 1
      if rev then path = path:sub(#rev + 2) end
      local hit = target(path, tonumber(line), rev)
      hit.code = code
      table.insert(hits, hit)
    end
    done(hits, not ok and #text > 0)
  end)
end

local function symbol(code)
  return code:match("%f[%w]function%s+[%w_%.:]-([%w_]+)%s*%(")
    or code:match("%f[%w]def%s+([%w_]+)") or code:match("%f[%w]fn%s+([%w_]+)")
    or code:match("%f[%w]func%s+([%w_]+)") or code:match("%f[%w]class%s+([%w_]+)")
    or code:match("const%s+([%w_]+)%s*=%s*%b()%s*=>")
end

local function references(git, rev, path, name, done)
  if not name or #name < 2 then return done({}, 0, false) end
  grep(git, rev, { "-F", "-w", "-m", "1", "-e", name }, { ":(exclude,icase)*.md" }, function(hits, partial)
    local matches, tests = {}, 0
    for _, hit in ipairs(hits) do
      if hit.path ~= path then
        hit.test = require("review.impact").is_test(hit.path)
        hit.match, hit.col = name, (hit.code:find(name, 1, true) or 1) - 1
        if hit.test then tests = tests + 1 end
        table.insert(matches, hit)
      end
    end
    done(matches, tests, partial)
  end)
end

local function project(git, rev, ready)
  local paths = {}
  for _, ext in ipairs(extensions) do table.insert(paths, "*." .. ext) end
  grep(git, rev, { "-m", "48", "-e", "[[:alpha:]]" }, paths, function(hits)
    local files, functions, sources, mentions = {}, {}, {}, {}
    for _, hit in ipairs(hits) do
      if not files[hit.path] then
        files[hit.path] = { path = hit.path, code = "", first = hit }
        table.insert(sources, files[hit.path])
      end
      local file = files[hit.path]
      file.code = file.code .. hit.code:gsub("[^!-~]", "")
      for word in hit.code:gmatch("[%w_]+") do
        local entry = mentions[word] or { count = 0 }
        if hit.path ~= entry.last then
          entry.last, entry.count = hit.path, entry.count + 1
          mentions[word] = entry
        end
      end
      hit.symbol = symbol(hit.code)
      if hit.symbol then table.insert(functions, hit) end
    end
    -- Start with an interesting connection, without running a separate
    -- repository-wide search for each candidate.
    table.sort(functions, function(a, b)
      local left, right = mentions[a.symbol].count, mentions[b.symbol].count
      if left ~= right then return left > right end
      if a.path ~= b.path then return a.path < b.path end
      return a.line < b.line
    end)
    if #functions == 0 then
      for _, file in ipairs(sources) do table.insert(functions, file.first) end
    end
    ready(sources, functions)
  end)
end

-- NUL-delimited numstat keeps paths literal. Store commit memberships, not
-- a quadratic map of every pair of files in a large commit.
local function history(git, head, ready)
  git({ "git", "log", "-60", "--no-merges", "--no-renames", "--numstat", "-z", "--no-ext-diff",
    "--no-textconv", "--format=%x00%x00%H%x00%at%x00%an%x00%s%x00", head, "--" }, function(text)
    local by_path, ranked, patches = {}, {}, {}
    local n = 0
    local next_field = text:gmatch("([^%z]*)%z")
    local commit
    for field in next_field do
      if field:match("^%x+$") then
        local at, author, subject = next_field(), next_field(), next_field()
        if not subject then break end
        n = n + 1
        commit = { sha = field, at = tonumber(at), author = author, subject = subject, paths = {} }
      elseif commit then
        local add, del, path = field:match("^\n?(%d+)\t(%d+)\t(.+)$")
        if path then
          local file = by_path[path]
          if not file then
            file = { path = path, commits = {}, authors = {}, at = commit.at, size = tonumber(add) + tonumber(del) }
            by_path[path] = file
            table.insert(ranked, file)
          end
          file.authors[commit.author] = true
          table.insert(file.commits, commit)
          table.insert(commit.paths, path)
          if tonumber(add) > 0 and tonumber(del) > 0 then commit.edit = commit.edit or path end
          if #commit.paths == 1 then table.insert(patches, commit) end
        end
      end
    end
    table.sort(ranked, function(a, b)
      if #a.commits ~= #b.commits then return #a.commits > #b.commits end
      return a.path < b.path
    end)
    ready(by_path, ranked, patches, n)
  end)
end

local function hotspot(file, total)
  local together, paths = {}, {}
  for _, commit in ipairs(file.commits) do
    for _, path in ipairs(commit.paths) do
      if path ~= file.path then
        if not together[path] then table.insert(paths, path) end
        together[path] = (together[path] or 0) + 1
      end
    end
  end
  table.sort(paths, function(a, b)
    if together[a] ~= together[b] then return together[a] > together[b] end
    return a < b
  end)
  local rev = file.commits[1].sha
  local rows = {
    { "HOTSPOT   /   last " .. count(total, "commit"), "Type" },
    { file.path, "File", target(file.path, 1, rev) },
    { count(#file.commits, "change") .. "  ·  " .. count(vim.tbl_count(file.authors), "author") ..
      "  ·  " .. age(file.at), "Meta" },
  }
  if #paths > 0 then table.insert(rows, { "Changed together", "Type" }) end
  for i = 1, math.min(3, #paths) do
    local path = paths[i]
    local both
    for _, commit in ipairs(file.commits) do
      if vim.list_contains(commit.paths, path) then both = commit.sha break end
    end
    table.insert(rows, { together[path] .. "×  " .. path, "Link", target(path, 1, both) })
  end
  return rows
end

local function replay(git, commit, done)
  local path = commit.edit or commit.paths[1]
  git({ "git", "show", "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "--format=",
    "-U0", commit.sha, "--", ":(literal)" .. path }, function(text)
    local old, new, added, patch = text:match("\n@@ %-(%d+)[,%d]* %+(%d+),?(%d*) @@[^\n]*\n(.*)")
    if not patch then return done() end
    local deleted = added == "0"
    local hit = target(path, tonumber(deleted and old or new), commit.sha .. (deleted and "^" or ""))
    local rows = {
      { "HISTORY   /   " .. commit.sha:sub(1, 7) .. "  ·  " .. age(commit.at) .. "  ·  " .. commit.author, "Type" },
      { commit.subject, "Meta" }, { path .. ":" .. hit.line, "File", hit },
    }
    local minus, plus = 0, 0
    for line in patch:gmatch("[^\n]+") do
      local sign = line:sub(1, 1)
      if sign == "@" then break end
      if sign == "-" and minus < 2 or sign == "+" and plus < 3 then
        if sign == "-" then minus = minus + 1 else plus = plus + 1 end
        table.insert(rows, { sign .. " " .. line:sub(2), sign == "-" and "Old" or "New" })
      end
    end
    done(rows)
  end)
end

function M.start(state, git, read)
  local rev = state.snapshot and state.head or nil
  local atlas = { sources = {}, stats = {} }
  local symbols, ranked, patches, total = {}, {}, {}, 0
  function atlas.resample()
    local token = {}
    atlas.sampling = token
    project(git, rev, function(files, hits)
      if atlas.sampling ~= token then return end
      atlas.sampling = nil
      atlas.sources, symbols = files, hits
    end)
  end
  local function refresh(head)
    atlas.resample()
    if not head then return end
    atlas.head = head
    history(git, head, function(files, top, commits, n)
      if head == atlas.head then atlas.stats, ranked, patches, total = files, top, commits, n end
    end)
  end
  atlas.refresh = refresh
  refresh(state.activity_head or state.head)

  function atlas.related(path, lines, done)
    local name
    for _, row in ipairs(lines) do
      name = symbol(row[2])
      if name then break end
    end
    references(git, rev, path, name or vim.fn.fnamemodify(path, ":t:r"), done)
  end

  -- Source and Connections follow one symbol from its definition to matches
  -- in other files. Fetch the snippet again so saves aren't replayed as new.
  function atlas.page(index, done)
    local turn, mode = math.floor(index / 4), index % 4
    if mode == 2 and #patches > 0 then return replay(git, patches[1 + turn % #patches], done) end
    if mode == 3 and #ranked > 0 then return done(hotspot(ranked[1 + turn % math.min(8, #ranked)], total)) end
    if mode > 1 or #symbols == 0 then return done() end
    local hit = symbols[1 + turn % #symbols]
    local name = hit.symbol or vim.fn.fnamemodify(hit.path, ":t:r")
    references(git, rev, hit.path, name, function(matches, tests, partial)
      local stats = atlas.stats[hit.path]
      local summary = count(#matches, "matching file") .. "  ·  " .. count(tests, "test file")
      if partial then summary = summary .. "  ·  partial" end
      if stats then summary = summary .. "  ·  committed " .. age(stats.at) end
      local links = mode == 1
      if links and #matches == 0 then return done() end
      local rows = {
        { links and "CONNECTIONS" or "SOURCE", "Type" },
        { hit.path .. ":" .. hit.line, "File", hit },
        { summary, "Meta" },
      }
      if links then
        for i = 1, math.min(#matches, 5) do
          local item = matches[i]
          table.insert(rows, { item.path .. ":" .. item.line .. (item.test and "   test" or ""), "Link", item })
        end
        return done(rows)
      end
      read(hit, function(text)
        if not text or text == "" then return done() end
        local lines = vim.split(text, "\n", { plain = true })
        if lines[hit.line] ~= hit.code then return done() end
        rows[2][3] = vim.tbl_extend("force", hit, { text = text })
        for i = hit.line, math.min(#lines, hit.line + 4) do
          if lines[i] == "" and i > hit.line then break end
          table.insert(rows, { lines[i], "Code" })
          if lines[i]:match("^%s*}%s*$") or lines[i]:match("^%s*end%s*$") then break end
        end
        done(rows)
      end)
    end)
  end
  return atlas
end

return M
