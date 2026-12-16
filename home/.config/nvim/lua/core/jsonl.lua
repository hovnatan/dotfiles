-- :Jsonl opens the current .jsonl file through jq, as the read-only buffer jq://FILE.
-- CTRL-^ goes back to the file; :e in the copy, or :Jsonl again in the file, refreshes it.
-- A fold hides whole lines and a .jsonl record is one line, so only the unfolded copy can
-- be folded.
vim.api.nvim_create_autocmd("BufReadCmd", {
  pattern = "jq://*",
  callback = function(ev)
    local file = vim.api.nvim_buf_get_name(ev.buf):gsub("^jq://", "")
    local jq = vim.system({ "jq", ".", file }, { text = true }):wait()
    vim.bo.modifiable = true
    vim.api.nvim_buf_set_lines(ev.buf, 0, -1, true, vim.split(vim.trim(jq.stdout), "\n"))
    vim.bo.modifiable = false
    vim.bo.buftype = "nowrite"
    vim.bo.filetype = "json"
    -- A log still being written, or cut off, can end in half a record.
    if jq.code ~= 0 then
      vim.notify("jq:// shows only the records before this error: " .. vim.trim(jq.stderr), vim.log.levels.ERROR)
    end
  end,
})

vim.api.nvim_create_user_command("Jsonl", function()
  local file = vim.api.nvim_buf_get_name(0)
  if vim.fn.filereadable(file) == 0 then
    error(":Jsonl reads the file on disk, and this buffer has none")
  end
  local copy = "jq://" .. file
  local loaded = vim.fn.bufloaded(copy) == 1
  vim.cmd.edit({ copy, magic = { file = false } })
  if loaded then
    vim.cmd.edit()
  end
end, { desc = "Open this .jsonl file unfolded through jq" })
