local M = {}

-- Only small local ref/config lookups block. Walking history or reading the
-- index in a large repository can take much longer.
local function read(...)
  local result = vim.system({ "git", ... }, { text = true }):wait(3000)
  if result.code == 0 and result.stdout ~= "" then
    return vim.trim(result.stdout)
  end
end

local function commit(ref)
  return read("rev-parse", "--verify", "--end-of-options", ref .. "^{commit}")
end

local function target(branch)
  if (vim.env.REVIEW_BASE or "") ~= "" then return vim.env.REVIEW_BASE end
  local configured = (branch and read("config", "--get", "branch." .. branch .. ".reviewBase"))
    or read("config", "--get", "review.base")
    or read("symbolic-ref", "--short", "refs/remotes/origin/HEAD")
  if configured then return configured end
  for _, ref in ipairs({ "origin/main", "main", "origin/master", "master" }) do
    if commit(ref) then return ref end
  end
end

-- Git's private and common metadata paths differ only for linked worktrees.
-- The first worktree record describes the primary checkout (or bare cache).
local function workspace(state)
  local dirs = read("rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir")
  local private, common = (dirs or ""):match("^([^\n]+)\n(.+)$")
  state.linked = private ~= common
  state.repository = state.root
  if state.linked then
    local list = read("worktree", "list", "--porcelain", "-z")
    state.repository = (list or ""):match("^worktree ([^%z]+)") or common
  end
  state.project = state.remote and state.name or vim.fs.basename(state.repository)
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
  if not state.head then
    if branch and (vim.env.REVIEW_BASE or "") == "" and vim.env.REVIEW_MODE ~= "snapshot" then return ready() end
    return fail("No HEAD commit. Review a branch with at least one commit.")
  end
  -- A repository with a nonstandard default branch can still review local edits.
  local ref = target(branch) or "HEAD"
  state.base = state.remote and vim.env.REVIEW_TARGET or ref
  local base = commit(ref)
  if not base then return fail("Unknown base: " .. state.base .. ". Fetch it locally or use --base.") end

  vim.system({ "git", "merge-base", base, state.head }, { text = true }, vim.schedule_wrap(function(result)
    if result.code ~= 0 then
      return fail("No merge base with " .. state.base .. ". Check the ref and shallow history.")
    end
    state.ancestor = vim.trim(result.stdout)
    local mode = vim.env.REVIEW_MODE or "auto"
    state.snapshot = mode == "snapshot"
    state.watch = mode == "watch" or mode == "live" or (mode == "auto" and not state.remote)
    state.untracked = state.watch and mode ~= "live"
    ready()
  end))
end

return M
