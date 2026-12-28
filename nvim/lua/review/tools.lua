local api = vim.api
local M = {}
local scripts = { "typescript", "typescriptreact", "javascript", "javascriptreact", "vue" }

local workspace_file = require("review.audit").workspace_file
local workspace = require("review").root
local eslint = workspace .. "/node_modules/.bin/eslint"

local function root(buf, on_dir)
  if workspace_file(buf) then on_dir(workspace) end
end

local function lint(buf)
  if not workspace_file(buf) or not vim.tbl_contains(scripts, vim.bo[buf].filetype) then return end
  if vim.fn.executable(eslint) == 0 then return end
  vim.api.nvim_buf_call(buf, function()
    require("lint").try_lint("eslint", { cwd = workspace })
  end)
end

function M.servers()
  local vue = {
    name = "@vue/typescript-plugin", location = vim.env.REVIEW_SITE .. "/tools/node_modules/@vue/language-server",
    languages = { "vue" }, configNamespace = "typescript",
  }
  return {
    vtsls = {
      filetypes = scripts, root_dir = root,
      settings = { vtsls = { tsserver = { globalPlugins = { vue } } } },
    },
    -- nvim-lspconfig supplies the Vue 3 tsserver request forwarding handler.
    vue_ls = { root_dir = root },
  }
end

function M.setup_lint()
  require("lint").linters.eslint.stream = "both"
  api.nvim_create_autocmd("FileType", {
    callback = function(event) lint(event.buf) end,
  })
end

function M.lint()
  if vim.fn.executable(eslint) == 0 then
    return vim.notify("Missing project ESLint in node_modules/.bin", vim.log.levels.WARN)
  end
  lint(api.nvim_get_current_buf())
end

function M.typecheck(state)
  if not state.trusted then return vim.notify("Restart with --trust to run project checks") end
  if state.checking then return vim.notify("Type check already running") end
  local bin = state.root .. "/node_modules/.bin/"
  local tool = vim.fn.executable(bin .. "vue-tsc") == 1 and "vue-tsc" or "tsc"
  if vim.fn.executable(bin .. tool) == 0 then
    return vim.notify("Missing project vue-tsc or tsc in node_modules/.bin", vim.log.levels.WARN)
  end
  state.checking, state.check = true, tool .. "…"
  vim.cmd.redrawstatus()
  -- Incremental projects can still emit build info with --noEmit.
  local cmd = { bin .. tool, "--noEmit", "--pretty", "false", "--tsBuildInfoFile", vim.fn.tempname() }
  local ok, job = pcall(vim.system, cmd, { text = true, cwd = state.root }, vim.schedule_wrap(function(res)
    state.checking = false
    local output = vim.trim((res.stdout or "") .. "\n" .. (res.stderr or ""))
    local items = {}
    for line in output:gmatch("[^\n]+") do
      local file, row, col, message = line:match("^(.+)%((%d+),(%d+)%):%s*(.*)$")
      if file then
        table.insert(items, {
          filename = file:sub(1, 1) == "/" and file or vim.fs.joinpath(state.root, file), lnum = tonumber(row),
          col = tonumber(col), text = message, type = "E",
        })
      elseif line:match("^%s") and #items > 0 then
        items[#items].text = items[#items].text .. " " .. vim.trim(line)
      else
        table.insert(items, { text = line })
      end
    end
    if res.code ~= 0 and #items == 0 then
      items[1] = { text = tool .. " exited " .. res.code .. ". Check project dependencies." }
    end
    vim.fn.setqflist({}, " ", { title = tool .. " • working tree", items = items })
    state.check = res.code == 0 and "types OK" or ("type errors " .. #items)
    vim.cmd.redrawstatus()
    if #items == 0 then
      vim.notify(tool .. " passed")
    else
      vim.cmd("botright copen 8")
      vim.wo.statusline = ""
    end
  end))
  if not ok then
    state.checking, state.check = false, "type check failed"
    vim.notify("Cannot start " .. tool .. ": " .. tostring(job), vim.log.levels.ERROR)
  end
end

return M
