-- The Rex pane of /grammar: nvim on the session's slips, following the file's end the way
-- tail -f does until the cursor is moved up. 'autoread' brings the new text in.
vim.opt_local.spell = false
vim.opt_local.foldenable = false

local last

local function to_end()
  vim.cmd("normal! Gzb")
  last = vim.fn.line("$")
end

to_end()
vim.api.nvim_create_autocmd("FileChangedShellPost", {
  buffer = 0,
  callback = function()
    if vim.fn.line(".") >= last then
      to_end()
    else
      last = vim.fn.line("$")
    end
  end,
})
