-- Edit these defaults and rebuild the image to customize review commands.
local K = {
  files = "<leader>e", focus = "<leader>re", layout = "<leader>ri", context = "<leader>rc",
  next_file = "]f", prev_file = "[f", next_hunk = "]c", prev_hunk = "[c",
  source = "<leader>rs", check = "<leader>rt", lint = "<leader>rl", results = "<leader>rq",
  info = "<leader>rh", help = "<leader>?", diagnostics = "<leader>xx", detail = "<leader>cd",
  search = "<leader>/", find = "<leader>ff", symbols = "<leader>ss", workspace = "<leader>sS",
  definition = "gd", references = "gr", implementation = "gI", type = "gy", hover = "K",
  terminal = "<C-\\>", quit = "<leader>qq",
}

function K.setup(state)
  local tools = require("review.tools")
  local function map(key, action, desc)
    vim.keymap.set("n", key, action, { desc = desc, silent = true })
  end
  local function trusted(action)
    return function()
      if state.trusted then return action() end
      vim.notify("Restart with --trust to enable project tools", vim.log.levels.WARN)
    end
  end
  local function explore(action)
    return function()
      if require("codediff").get_session() and not state.source() then return end
      action()
    end
  end
  local function project_picker(name)
    return function()
      if require("codediff").get_session() then state.open_source_tab() end
      Snacks.picker[name]()
    end
  end
  require("which-key").add({
    { "<leader>r", group = "Review" }, { "<leader>f", group = "Files" },
    { "<leader>s", group = "Symbols" }, { "<leader>x", group = "Diagnostics" },
    { "<leader>q", group = "Quit" },
  })
  map(K.source, state.source, "Source / return to review")
  map(K.check, function() tools.typecheck(state) end, "Check project types")
  map(K.lint, trusted(tools.lint), "ESLint current file")
  map(K.results, "<cmd>botright copen 8<cr>", "Check results")
  map(K.info, function() require("review.ui").info(state, K) end, "Review guide and session info")
  map(K.help, function() Snacks.picker.keymaps() end, "Find keybindings")
  map(K.find, project_picker("files"), "Find files")
  map(K.search, project_picker("grep"), "Search project")
  map(K.diagnostics, project_picker("diagnostics"), "Diagnostics")
  map(K.detail, vim.diagnostic.open_float, "Show diagnostic")
  map(K.hover, trusted(vim.lsp.buf.hover), "Hover documentation")
  map(K.definition, trusted(explore(vim.lsp.buf.definition)), "Go to definition")
  map(K.type, trusted(explore(vim.lsp.buf.type_definition)), "Type definition")
  map(K.implementation, trusted(explore(vim.lsp.buf.implementation)), "Go to implementation")
  map(K.references, trusted(explore(function() Snacks.picker.lsp_references() end)), "Find references")
  map(K.symbols, trusted(explore(function() Snacks.picker.lsp_symbols() end)), "Document symbols")
  map(K.workspace, trusted(explore(function() Snacks.picker.lsp_workspace_symbols() end)), "Workspace symbols")
  map(K.quit, "<cmd>confirm qall<cr>", "Quit review")
  vim.keymap.set({ "n", "t" }, K.terminal, function() Snacks.terminal() end, { desc = "Terminal" })
  vim.keymap.set("i", "jk", "<Esc>", { desc = "Leave insert mode" })
  -- Opening a check result directly in a diff pane would replace its buffer.
  vim.api.nvim_create_autocmd("FileType", {
    pattern = "qf",
    callback = function(event)
      vim.keymap.set("n", "<CR>", function()
        local line = vim.fn.line(".")
        if require("codediff").get_session() then
          vim.cmd.cclose()
          state.open_source_tab()
        end
        vim.cmd.cc(line)
      end, { buffer = event.buf, desc = "Open issue in source" })
    end,
  })
end

return K
