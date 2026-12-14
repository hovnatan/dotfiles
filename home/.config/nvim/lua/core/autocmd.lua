vim.api.nvim_create_augroup("highlight_yank", { clear = true })
vim.api.nvim_create_autocmd("TextYankPost", {
  group = "highlight_yank",
  pattern = "*",
  callback = function()
    vim.hl.hl_op({ timeout = 250 })
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = "c,cpp,java",
  callback = function()
    vim.bo.commentstring = "// %s"
  end,
})

-- Neovim's TUI turns on xterm modifyOtherKeys level 2 (ESC[>4;2m) at start
-- but only pops the kitty keyboard protocol (ESC[<u) at exit, so the terminal
-- keeps encoding modified keys as escape sequences for whatever runs next
-- (a program reading only legacy keys, like fzf, then sees them as text).
-- Seen with nvim 0.12.5; hand the mode back on the way out.
vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    vim.api.nvim_ui_send("\27[>4;0m")
  end,
})

-- Autosave every modified file buffer when leaving a buffer or the window.
-- Not `:wa`: that stops at the first buffer it cannot write, and BufLeave
-- also fires inside plugins' window changes, so its error breaks them.
-- Skipped by design:
--   - unnamed and special (nofile, terminal, ...) buffers: nothing to save to
--   - E13, a buffer named after a file it was not loaded from, which only an
--     explicit :w! should overwrite. Seen with neogit's commit editor: it
--     names a fresh buffer .git/COMMIT_EDITMSG without reading the file, so
--     `c c` then the >2s console window made :wa fail (2026-09-24).
-- Any other write failure (permissions, full disk) still raises.
vim.api.nvim_create_autocmd({ "FocusLost", "BufLeave" }, {
  pattern = "*",
  callback = function()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      local bo = vim.bo[buf]
      if
        vim.api.nvim_buf_is_loaded(buf)
        and bo.buftype == ""
        and bo.modified
        and not bo.readonly
        and vim.api.nvim_buf_get_name(buf) ~= ""
      then
        local ok, err = pcall(vim.api.nvim_buf_call, buf, function()
          vim.cmd("update")
        end)
        if not ok and not tostring(err):find("E13:", 1, true) then
          error(err, 0)
        end
      end
    end
  end,
})

-- pip requirements files that nvim leaves as `text` (and so would get the
-- prose settings below: spell checking every package name, wrapping at 80).
-- Built in, it knows requirements.txt, requirements-*.txt and *-requirements.txt,
-- but not requirements_test.txt, and its requirements/*.txt rule is anchored
-- to the path's start, so requirements/base.txt only matches when opened by
-- that relative path.
vim.filetype.add({
  pattern = {
    ["requirements.*%.txt"] = "requirements",
    [".*/requirements/[^/]*%.txt"] = "requirements",
  },
})

-- Wrap widths, which 'colorcolumn' (core/options.lua) marks one column past:
--   prose            90  the top of Butterick's 45-90, what markdownlint holds
--                        prose to and Claude Code folds replies at
--   commit messages  72  git's convention: git log and GitHub show them unwrapped
--   Python           88  ruff's line length; its ftplugin leaves out
--                        formatoptions "t", so only comments wrap as you type
vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown,text,rst,tex,latex",
  callback = function()
    vim.bo.textwidth = 90
    vim.opt_local.spell = true
  end,
})
vim.api.nvim_create_autocmd("FileType", {
  pattern = "NeogitCommitMessage,gitcommit",
  callback = function()
    vim.bo.textwidth = 72
    vim.opt_local.spell = true
  end,
})
vim.api.nvim_create_autocmd("FileType", {
  pattern = "python",
  callback = function()
    vim.bo.textwidth = 88
  end,
})

-- Markdown folds from nvim's bundled treesitter query
-- ($VIMRUNTIME/queries/markdown/folds.scm): a heading's section (nested by
-- level, so zc on "## Install" folds up to the next ## or #), a fenced code
-- block, a nested list. Not the ftplugin's g:markdown_folding: it finds
-- headings by regex and skips code by vim syntax groups, which are off under
-- treesitter highlighting, so a "# comment" in a bash block began a fold.
-- foldtext="" draws the folded line as the line itself, highlighted, then
-- "...". All open on entry (foldlevelstart=99, core/options.lua):
--   zc / zo / za  close / open / toggle the one under the cursor
--   zM / zR       close / open all    zm / zr  one level more / less
vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  callback = function()
    vim.wo[0][0].foldmethod = "expr"
    vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
    vim.wo[0][0].foldtext = ""
  end,
})

vim.api.nvim_create_autocmd("BufWritePost", {
  pattern = "*.sh",
  callback = function()
    vim.cmd("!chmod +x %:p")
  end,
})

vim.api.nvim_create_autocmd({ "BufRead", "BufNewFile" }, {
  pattern = "*.gyp",
  callback = function()
    vim.bo.filetype = "json"
  end,
})

vim.api.nvim_create_autocmd({ "BufReadPost" }, {
  pattern = { "*" },
  callback = function()
    local ft = vim.opt_local.filetype:get()
    -- don't apply to git messages
    if ft:match("commit") or ft:match("rebase") then
      return
    end
    -- get position of last saved edit
    local markpos = vim.api.nvim_buf_get_mark(0, '"')
    local line = markpos[1]
    local col = markpos[2]
    -- if in range, go there
    if (line > 1) and (line <= vim.api.nvim_buf_line_count(0)) then
      vim.api.nvim_win_set_cursor(0, { line, col })
    end
  end,
})

-- A directory listing (the built-in browser, - in core/keymaps.lua) goes
-- once it is left: left to 'hidden', every folder visited stays in the
-- buffer list, which <space>b and <S-Tab> then walk through.
vim.api.nvim_create_autocmd("FileType", {
  pattern = "directory",
  callback = function()
    vim.bo.bufhidden = "delete"
  end,
})
