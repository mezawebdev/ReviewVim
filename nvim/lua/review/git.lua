local M = {}

-- Only small local ref/config lookups block. Walking history or reading the
-- index in a large repository can take much longer.
local function read(...)
  local result = vim.system({ "git", ... }, { text = true, cwd = require("review").root }):wait(3000)
  if result.code == 0 and result.stdout ~= "" then
    return vim.trim(result.stdout)
  end
end

local function commit(ref)
  return read("rev-parse", "--verify", "--end-of-options", ref .. "^{commit}")
end

local function target(state, branch)
  if (vim.env.REVIEW_BASE or "") ~= "" then return vim.env.REVIEW_BASE end
  local configured = (branch and read("config", "--get", "branch." .. branch .. ".reviewBase"))
    or read("config", "--get", "review.base")
  if configured then return configured end
  if state.watch and not state.remote then return "HEAD" end
  local default = read("symbolic-ref", "--short", "refs/remotes/origin/HEAD")
  if default then return default end
  for _, ref in ipairs({ "origin/main", "main", "origin/master", "master" }) do
    if commit(ref) then return ref end
  end
end

-- Git's private and common metadata paths differ only for linked worktrees.
-- The first worktree record describes the primary checkout (or bare cache).
local function workspace(state)
  local dirs = read("rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir")
  local private, common = (dirs or ""):match("^([^\n]+)\n(.+)$")
  state.git_dir = private
  state.linked = private ~= common
  state.repository = state.root
  if state.linked then
    local list = read("worktree", "list", "--porcelain", "-z")
    state.repository = (list or ""):match("^worktree ([^%z]+)") or common
  end
  state.project = state.remote and state.name or vim.fs.basename(state.repository)
end

-- Resolve a complete range before scanning. The UI only adopts it once
-- the paths and counts for that same range have been read successfully.
function M.range(state, head, branch, done)
  local ref = state.ref
  if not ref or (branch or false) ~= state.local_branch then ref = target(state, branch) or "HEAD" end
  local range = {
    head = head, branch = state.remote and vim.env.REVIEW_BRANCH or branch or head:sub(1, 10),
    ref = ref, local_branch = branch or false,
    base = state.remote and vim.env.REVIEW_TARGET or ref,
  }
  if ref == "HEAD" or ref == branch then
    range.ancestor, range.target = head, head
    return done(nil, range)
  end
  local opts = { cwd = state.root, text = true }
  vim.system({ "git", "rev-parse", "--verify", "--end-of-options", ref .. "^{commit}" }, opts,
    vim.schedule_wrap(function(result)
      if result.code ~= 0 then return done("Unknown base: " .. range.base .. ". Fetch it locally or use --base.") end
      range.target = vim.trim(result.stdout)
      if state.head == head and state.target == range.target then
        range.ancestor = state.ancestor
        return done(nil, range)
      end
      vim.system({ "git", "merge-base", range.target, head }, opts, vim.schedule_wrap(function(merge)
        if merge.code ~= 0 then return done("No merge base with " .. range.base .. ". Check the ref and shallow history.") end
        range.ancestor = vim.trim(merge.stdout)
        done(nil, range)
      end))
    end))
end

function M.resolve(state, ready, fail)
  if not state.trusted then
    -- A private Git config can associate tracked attributes with executables.
    local drivers = [[^(filter\..*\.(process|clean|smudge)|diff\..*\.(command|textconv)|diff\.external)$]]
    local config = vim.system({ "git", "config", "--get-regexp", drivers }):wait(3000)
    if config.code ~= 1 then
      return fail("Cannot rule out external Git drivers. Check Git config before using --trust.")
    end
  end
  local branch = read("symbolic-ref", "-q", "--short", "HEAD")
  local expected = vim.env.REVIEW_EXPECTED_HEAD or ""
  state.head = commit("HEAD")
  if expected ~= "" and state.head ~= expected then
    return fail("Remote checkout changed before launch. Reopen the review to get a clean checkout.")
  end
  state.remote = expected ~= ""
  workspace(state)
  state.branch = state.remote and vim.env.REVIEW_BRANCH or branch or (state.head and state.head:sub(1, 10)) or "detached"
  local mode = vim.env.REVIEW_MODE or "auto"
  state.snapshot = mode == "snapshot"
  state.watch = mode == "watch" or mode == "live" or (mode == "auto" and not state.remote)
  state.untracked = state.watch and mode ~= "live"
  if not state.head then
    if branch and (vim.env.REVIEW_BASE or "") == "" and state.watch then return ready() end
    return fail("No HEAD commit. Review a branch with at least one commit.")
  end
  M.range(state, state.head, branch, function(err, range)
    if err then return fail(err) end
    for key, value in pairs(range) do state[key] = value end
    ready()
  end)
end

return M
