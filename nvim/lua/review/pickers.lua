local M = {}

function M.setup(state, keys, map, explore, trusted, copy)
  local function pick(name, opts, context)
    local function open() return Snacks.picker[name](vim.deepcopy(opts or {})) end
    return context and context(open) or open
  end
  local function picker(key, name, desc, opts, context)
    map(key, pick(name, opts, context), desc)
  end
  local panel = require("review.explorer")
  map(keys.explorer, function() panel.project(state.root) end, "Toggle project explorer")
  map("<leader>e", keys.explorer, "Toggle project explorer", { remap = true })
  map("<leader>fE", function() panel.project() end, "Explorer Snacks (cwd)")
  map("<leader>E", "<leader>fE", "Explorer Snacks (cwd)", { remap = true })
  picker("<leader>sb", "lines", "Buffer Lines", nil, explore)
  picker("<leader>sD", "diagnostics_buffer", "Buffer Diagnostics", nil, explore)
  picker("<leader>cl", "lsp_config", "LSP Info")

  -- Redirect symbol navigation from virtual revisions to the working file.
  for key, name in pairs({
    [keys.definition] = "definitions", [keys.type] = "type_definitions", [keys.implementation] = "implementations",
    [keys.references] = "references", [keys.symbols] = "symbols", [keys.workspace] = "workspace_symbols",
    gai = "incoming_calls", gao = "outgoing_calls",
  }) do
    local action = pick("lsp_" .. name, nil, explore)
    map(key, trusted(action), "LSP " .. name:gsub("_", " "), { nowait = key == keys.references })
  end

  for key, mode in pairs({
    [keys.diagnostics] = "diagnostics", ["<leader>xX"] = "diagnostics filter.buf=0",
    ["<leader>cs"] = "symbols", ["<leader>cS"] = "lsp", ["<leader>xL"] = "loclist",
    ["<leader>xQ"] = "qflist", ["<leader>xt"] = "todo", ["<leader>xT"] = "todo filter = {tag = {TODO,FIX,FIXME}}",
  }) do
    local cmd = mode:gsub("^(%w+)", "%1 toggle")
    map(key, explore(function() vim.cmd("Trouble " .. cmd) end), "Trouble " .. mode)
  end

  -- Git pickers normally check out a revision or apply a stash on Enter.
  local function history(key, name, label, context)
    picker("<leader>" .. key, name, label, {
      title = label .. " · Enter copies ID",
      confirm = function(p, item)
        p:close()
        local id = item and (item.stash or item.commit)
        if id then copy(id) end
      end,
    }, context)
  end
  history("gh", "git_log_file", "File History (current)", explore)
  history("gf", "git_log_file", "Git Current File History", explore)
  history("gb", "git_log_line", "Git Blame Line", explore)
  history("gH", "git_log", "File History (repo)")
  history("gl", "git_log", "Git Log")
  history("gL", "git_log", "Git Log (cwd)")
  history("gS", "git_stash", "Git Stash")
  -- LazyGit has no read-only mode. Use the non-mutating status picker.
  picker("<leader>gg", "git_status", "Git Status (review)", { cwd = state.root })
  picker("<leader>gG", "git_status", "Git Status (cwd)")
  vim.keymap.set({ "n", "x" }, "<leader>gY", function()
    Snacks.gitbrowse({ open = copy, notify = false })
  end, { desc = "Git Browse (copy)" })
  map("<leader>gd", function()
    local opts = {}
    if state.ancestor and vim.w.review_source ~= vim.api.nvim_get_current_buf() then
      opts.staged = false
      opts.cmd_args = { state.ancestor, state.snapshot and state.head or nil }
    end
    pick("git_diff", opts)()
  end, "Git Diff (hunks)")
end

return M
