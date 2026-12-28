local git_keys = { ["<Tab>"] = false, ["<c-r>"] = false }

-- Neovim gives a closing bottom split's rows to the nearest pane. Save
-- heights before Snacks creates the first shell, including on re-open.
local api, terminals = vim.api, {}
local function before_terminal(term)
  if vim.env.REVIEW_SETUP or term.opts.position ~= "bottom" then return end
  local tab = api.nvim_get_current_tabpage()
  term.meta.review_tab = tab
  if not terminals[tab] then
    local sizes = {}
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      if api.nvim_win_get_config(win).relative == "" then
        sizes[#sizes + 1] = { win = win, height = api.nvim_win_get_height(win) }
      end
    end
    terminals[tab] = { count = 0, sizes = sizes }
  end
  terminals[tab].count = terminals[tab].count + 1
end

local function after_terminal(term)
  local tab = term.meta.review_tab
  local saved = terminals[tab]
  if not saved then return end
  saved.count = saved.count - 1
  -- on_close runs before the split actually disappears. Multiple shells
  -- share one bottom row, so only restore after the last one leaves.
  vim.schedule(function()
    if saved.count > 0 or terminals[tab] ~= saved then return end
    terminals[tab] = nil
    for _, size in ipairs(saved.sizes) do
      local win = size.win
      if api.nvim_win_is_valid(win) and api.nvim_win_get_tabpage(win) == tab
        and api.nvim_win_get_height(win) ~= size.height then
        api.nvim_win_set_height(win, size.height)
      end
    end
  end)
end

return {
  "folke/snacks.nvim",
  -- No checkout edits, scratch sessions, or online GitHub pickers.
  keys = {
    { "<leader>.", false }, { "<leader>S", false }, { "<leader>dps", false },
    { "<leader>gi", false }, { "<leader>gI", false }, { "<leader>gp", false }, { "<leader>gP", false },
    { "<leader>su", false }, { "<leader>fp", false },
  },
  opts = {
    dashboard = { enabled = false },
    terminal = { win = { on_buf = before_terminal, on_close = after_terminal } },
    picker = {
      sources = {
        git_diff = { win = { input = { keys = git_keys } } },
        git_status = { win = { input = { keys = git_keys } } },
        explorer = {
          exclude = { ".git" },
          format = require("review.decorations").project, git_status_open = true,
          icons = { git = { enabled = false } },
          formatters = { file = { git_status_hl = false } },
          actions = { review_toggle = function() require("review.explorer").toggle() end },
          win = { list = { keys = {
            M = "toggle_maximize", o = "confirm", q = "close", t = "review_toggle",
            ["<Tab>"] = false, ["<S-Tab>"] = false,
            a = false, d = false, r = false, c = false, m = false, p = false,
          } } },
        },
      },
    },
  },
}
