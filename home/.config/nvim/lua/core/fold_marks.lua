-- Where the folds are, as text at the end of the line each starts on, in place of a fold
-- column and of the "+-- 13 lines" text that foldtext="" turns off (core/options.lua).
-- A click on a mark opens or closes its fold.
--
--   "agent": {  ▾              open: zc closes it (treesitter folds only)
--   "steps": [  ▸ 870 lines    closed: zo opens it
--   {  ▸ 81 lines  "step_id": 2, "timestamp": ...    closed, and its first line says
--                              nothing: what comes next, as far as the window goes
--
-- Drawn with each redraw and never stored, as in core/non_ascii.lua. In SpecialKey, which
-- both themes (core/theme.lua) make a quiet grey: NonText, the usual group for this, is
-- unreadable on a closed fold's background.
local ns = vim.api.nvim_create_namespace("fold_marks")

local OPEN_MARK = "  ▾"

-- Files, and read-only copies of one (a diff's old side, :Jsonl). Not the panels of
-- plugins, which draw their own signs.
local function has_marks(buf)
  local buftype = vim.bo[buf].buftype
  return buftype == "" or buftype == "nowrite"
end

-- Cut to the window (4 bytes a character at most) before measuring: a log's line can be
-- megabytes.
local function preview(first, last, room)
  if not vim.fn.getline(first):find("^%s*[%[{(]%s*$") then
    return ""
  end
  local text, width = " ", 1
  for line = first + 1, last - 1 do
    local piece = " " .. vim.trim(vim.fn.getline(line)):sub(1, 4 * room)
    text, width = text .. piece, width + vim.fn.strdisplaywidth(piece)
    if width > room then
      return vim.fn.strcharpart(text, 0, room - 1) .. "…"
    end
  end
  return text
end

-- nvim draws no "eol" text on a closed fold, so this one goes by column: after the line's
-- text, or over its end where the line is wider than the window.
local function closed_mark(win, first, last)
  local text = ("  ▸ %d lines "):format(last - first + 1)
  local info = vim.fn.getwininfo(win)[1]
  local room = math.max(0, info.width - info.textoff - vim.fn.strdisplaywidth(text))
  local col = math.min(vim.fn.strdisplaywidth(vim.fn.getline(first):sub(1, 4 * room)), room)
  return { virt_text = { { text .. preview(first, last, room - col), "SpecialKey" } }, virt_text_win_col = col }
end

local function mark(win, line)
  return vim.api.nvim_win_call(win, function()
    local last = vim.fn.foldclosedend(line)
    if last > 0 then
      return closed_mark(win, line, last)
    end
    if vim.wo.foldmethod ~= "expr" or vim.wo.foldexpr ~= "v:lua.vim.treesitter.foldexpr()" then
      return nil
    end
    -- ">2" where a fold starts; the number -1 on a new line, until it is parsed.
    if vim.startswith(tostring(vim.treesitter.foldexpr(line)), ">") then
      -- A low priority comes first: before gitsigns' blame, where on_mark() expects it.
      return { virt_text = { { OPEN_MARK, "SpecialKey" } }, virt_text_pos = "eol", priority = 1 }
    end
  end)
end

vim.api.nvim_set_decoration_provider(ns, {
  on_win = function(_, _, buf)
    return has_marks(buf)
  end,
  on_line = function(_, win, buf, row)
    local opts = mark(win, row + 1)
    if opts then
      opts.ephemeral = true
      opts.hl_mode = "combine"
      vim.api.nvim_buf_set_extmark(buf, ns, row, 0, opts)
    end
  end,
})

local function on_mark(pos)
  local buf = vim.api.nvim_win_get_buf(pos.winid)
  local opts = has_marks(buf) and mark(pos.winid, pos.line)
  if not opts then
    return false
  end
  if opts.virt_text_win_col then
    -- Below the end of the file, getmousepos() gives the last line: compare the row too.
    return pos.screenrow == vim.fn.screenpos(pos.winid, pos.line, 1).row
      and pos.wincol - vim.fn.getwininfo(pos.winid)[1].textoff > opts.virt_text_win_col
  end
  -- nvim leaves the cell right after the text empty and draws "eol" text from the next one.
  local mark_start = 1
  local mark_end = mark_start + vim.fn.strdisplaywidth(OPEN_MARK)
  local extra_target_cells = 1
  return pos.column > #vim.fn.getbufoneline(buf, pos.line)
    and pos.coladd >= mark_start
    and pos.coladd < mark_end + extra_target_cells
end

-- Quick clicks in a row arrive as the numbered keys. The click itself is not passed on:
-- the text moves under the mouse, and nvim would take the button's release for a drag.
for _, key in ipairs({ "<LeftMouse>", "<2-LeftMouse>", "<3-LeftMouse>", "<4-LeftMouse>" }) do
  vim.keymap.set("n", key, function()
    local pos = vim.fn.getmousepos()
    if not on_mark(pos) then
      return key
    end
    return ("<Cmd>call win_gotoid(%d) | %d | normal! za<CR>"):format(pos.winid, pos.line)
  end, { expr = true, desc = "Click, or toggle the fold whose mark is clicked" })
end
