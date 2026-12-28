-- Review never creates project directories on write.
vim.api.nvim_del_augroup_by_name("lazyvim_auto_create_dir")

-- Watch the parent directory so an agent's atomic file replacement doesn't
-- invalidate the watch. Revisions are synthetic and must never be reloaded.
local function watch_file(event)
  local buf = event.buf
  if not require("review.audit").workspace_file(buf) or vim.b[buf].review_watching then return end
  local path = vim.api.nvim_buf_get_name(buf)
  local watcher = vim.uv.new_fs_event()
  if not watcher then return end
  local name = vim.fs.basename(path)
  local pending = false
  local started = watcher:start(vim.fs.dirname(path), {}, function(err, file)
    if err or pending or file ~= name then return end
    pending = true
    vim.defer_fn(function()
      pending = false
      local stat = vim.uv.fs_lstat(path)
      if vim.api.nvim_buf_is_loaded(buf) and stat and stat.type == "file" then
        vim.cmd("silent! checktime " .. buf)
      end
      local state = require("review")
      if state.request_scan then state.request_scan() end
    end, 100)
  end)
  if not started then return watcher:close() end
  vim.b[buf].review_watching = true
  vim.api.nvim_create_autocmd({ "BufUnload", "BufFilePre" }, {
    buffer = buf, once = true,
    callback = function()
      vim.b[buf].review_watching = nil
      watcher:close()
    end,
  })
end

vim.api.nvim_create_autocmd({ "BufReadPost", "BufFilePost" }, { callback = watch_file })
vim.api.nvim_create_autocmd("TextYankPost", {
  callback = function()
    local event = vim.v.event
    if event.operator == "y" and event.regname == "" then
      require("vim.ui.clipboard.osc52").copy("+")(event.regcontents)
    end
  end,
})
