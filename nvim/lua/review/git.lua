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

function M.resolve(state, ready, fail)
  if not state.trusted then
    -- A private Git config can associate tracked attributes with executables.
    local drivers = [[^(filter\..*\.(process|clean|smudge)|diff\..*\.(command|textconv)|diff\.external)$]]
    local config = vim.system({ "git", "config", "--get-regexp", drivers }):wait(3000)
    if config.code ~= 1 then
      return fail("Cannot rule out external Git drivers. Check Git config before using --trust.")
    end
  end
  state.head = commit("HEAD")
  if not state.head then return fail("No HEAD commit. Review a branch with at least one commit.") end
  local expected = vim.env.REVIEW_EXPECTED_HEAD or ""
  if expected ~= "" and state.head ~= expected then
    return fail("GitHub checkout changed before launch. Reopen the review to get a clean checkout.")
  end
  local branch = read("symbolic-ref", "-q", "--short", "HEAD")
  state.github = expected ~= ""
  state.branch = state.github and vim.env.REVIEW_BRANCH or branch or "detached"
  local ref = target(branch)
  if not ref then return fail("No target found. Try rvim --base <branch>.") end
  state.base = state.github and vim.env.REVIEW_TARGET or ref
  local base = commit(ref)
  if not base then return fail("Unknown base: " .. state.base .. ". Fetch it locally or use --base.") end

  vim.system({ "git", "merge-base", base, state.head }, { text = true }, vim.schedule_wrap(function(result)
    if result.code ~= 0 then
      return fail("No merge base with " .. state.base .. ". Check the ref and shallow history.")
    end
    state.ancestor = vim.trim(result.stdout)
    state.empty = state.ancestor == state.head
      or read("rev-parse", state.ancestor .. "^{tree}") == read("rev-parse", state.head .. "^{tree}")
    local mode = vim.env.REVIEW_MODE or "auto"
    if mode == "snapshot" then
      state.snapshot = true
      return ready()
    end
    vim.system({ "git", "diff", "--no-ext-diff", "--no-textconv", "--quiet", state.head, "--" }, {},
      vim.schedule_wrap(function(diff)
        if diff.code ~= 0 and diff.code ~= 1 then return fail("Git diff failed: " .. diff.stderr) end
        state.dirty = diff.code == 1
        state.snapshot = state.dirty and mode ~= "live"
        ready()
      end))
  end))
end

return M
