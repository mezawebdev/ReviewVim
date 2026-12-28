-- Personal mappings in ~/.config/rvim/lua/config/keymaps.lua load after these.
local K = {
  files = "<leader>rb", focus = "<leader>re", layout = "<leader>ri", context = "<leader>rc",
  next_file = "<Tab>", prev_file = "<S-Tab>", next_hunk = "]c", prev_hunk = "[c", explorer = "<leader>fe",
  source = "<leader>rs", activity = "<leader>ra", impact = "<leader>rp",
  dashboard = "<leader>rd", info = "<leader>rh", help = "<leader>?", diagnostics = "<leader>xx", detail = "<leader>cd",
  symbols = "<leader>ss", workspace = "<leader>sS",
  definition = "gd", references = "gr", implementation = "gI", type = "gy", hover = "K",
  quit = "<leader>qq",
}

local function copy(value)
  vim.fn.setreg('"', value)
  require("vim.ui.clipboard.osc52").copy("+")({ value })
  vim.notify("Copied: " .. value)
end

local function copy_path(state, absolute)
  local path = state.path(0)
  if not path then return vim.notify("Select a file first") end
  if absolute then path = vim.fs.joinpath(state.root, path) end
  copy(path)
end

local function review(state, map)
  local diff = require("review.diff")
  local panel = require("review.explorer")
  map(K.dashboard, require("review.dashboard").toggle, "Toggle review panels and Explorer previews")
  map("<leader>rm", function() require("review.rain").toggle(state) end, "Toggle code rain")
  map(K.activity, function() require("review.activity").open(state) end, "Recent activity")
  map(K.impact, function()
    panel.focus_code()
    require("review.impact").open(state)
  end, "Show Blast Radius for the symbol under the cursor")
  map(K.files, panel.toggle, "Switch all files / changes")
  map(K.focus, function() panel.changes(true) end, "Focus changed files")
  map(K.layout, diff.layout, "Inline / side by side")
  map("g<C-x>", diff.layout, "Inline / side by side")
  map(K.context, diff.context, "Fold unchanged context")
  map(K.source, diff.source, "Source / inline diff")
  map("g?", function() require("review.ui").info(state, K) end, "Review guide")
  for key, direction in pairs({ [K.next_file] = 1, [K.prev_file] = -1, ["[F"] = "first", ["]F"] = "last" }) do
    local label = ({ [1] = "Next", [-1] = "Previous", first = "First", last = "Last" })[direction]
    map(key, function()
      panel.focus_code()
      diff.navigate(direction)
    end, label .. " changed file")
  end
end

local function paths(state, map)
  for _, command in ipairs({ "CopyRelFilePath", "CopyAbsFilePath" }) do
    vim.api.nvim_create_user_command(command, function() copy_path(state, command == "CopyAbsFilePath") end, {})
  end
  map("<leader>fy", "<cmd>CopyRelFilePath<cr>", "Copy relative path")
  map("<leader>fY", "<cmd>CopyAbsFilePath<cr>", "Copy host path")
end

function K.setup(state)
  local function map(key, action, desc, opts)
    vim.keymap.set("n", key, action, vim.tbl_extend("force", { desc = desc, silent = true }, opts or {}))
  end
  local function trusted(action)
    return function()
      if state.trusted then return action() end
      vim.notify("Restart with --trust to enable project tools", vim.log.levels.WARN)
    end
  end
  local function explore(action)
    return function()
      require("review.explorer").focus_code()
      if vim.b.review_path then
        require("review.diff").source()
        if vim.b.review_path then return end
      end
      return action()
    end
  end
  paths(state, map)
  require("review.navigation").setup(map, explore)
  require("review.pickers").setup(state, K, map, explore, trusted, copy)
  review(state, map)
  map(K.info, function() require("review.ui").info(state, K) end, "Review guide and session info")
  map(K.hover, trusted(function() vim.lsp.buf.hover() end), "Hover documentation")
  map("gK", trusted(function() vim.lsp.buf.signature_help() end), "Signature Help")
  map("gD", trusted(explore(vim.lsp.buf.declaration)), "Goto Declaration")
  map(K.quit, "<cmd>confirm qall<cr>", "Quit review")
end

return K
