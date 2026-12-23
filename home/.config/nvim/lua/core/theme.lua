-- The colorscheme that ~/.dotfiles/theme names, matched to the terminal's theme of the
-- same name (Ghostty, Rex). Light or dark follows 'background', which nvim detects from
-- the terminal. Read once, at start.

-- Italics for comments and markdown *emphasis* only: gruvbox also slants every string by
-- default, so italic meant two unrelated things, and strings are common enough that much
-- of the code leaned (until 2026-11-13).
-- Its default contrast is the palette of Ghostty's Gruvbox Light/Dark. Gruvbox Material
-- was tried first on 2026-09-24 and looked off.
local function gruvbox()
  require("gruvbox").setup({ italic = { strings = false, folds = false } })
end

-- What the port (c3e2251e) gets wrong for this config: comments, in Flexoki's own tx-3,
-- are too faint to read (2:1 in light, 2.6:1 in dark; tx-2 is 5:1), matches in dark are pale text on
-- yellow (1.5:1), diffs are solid colours that syntax colours cannot be read on, Folded
-- is text in a background shade (1.5:1), and QuickFixLine, MoreMsg, Question and
-- SpecialKey, which core/fold_marks.lua draws in, name colours its palette lacks. Black on
-- the 400 shades reads in light and dark alike. The diff tints are Flexoki's own 900/800 and
-- 100/200 steps, as in home/.claude/themes/variants/flexoki-*.json.
local function flexoki()
  vim.api.nvim_create_autocmd("ColorScheme", {
    pattern = "flexoki",
    callback = function()
      local c = require("flexoki.palette").palette()
      local diff = vim.o.background == "dark"
          and { add = "#252D09", change = "#12253B", delete = "#3E1715", text = "#163B66" }
        or { add = "#DDE2B2", change = "#E1ECEB", delete = "#FFCABB", text = "#ABCFE2" }
      for group, highlight in pairs({
        Comment = { fg = c["tx-2"], italic = true },
        Search = { fg = "#100F0F", bg = c["ye"] },
        IncSearch = { fg = "#100F0F", bg = "#DA702C" },
        CurSearch = { fg = "#100F0F", bg = "#DA702C" },
        Substitute = { fg = "#100F0F", bg = "#879A39" },
        QuickFixLine = { bg = diff.text },
        MoreMsg = { fg = c["or"] },
        Question = { fg = c["or"] },
        DiffAdd = { bg = diff.add },
        DiffChange = { bg = diff.change },
        DiffDelete = { bg = diff.delete },
        DiffText = { bg = diff.text },
        Folded = { bg = c["ui"] },
        SpecialKey = { fg = c["tx-2"] },
      }) do
        vim.api.nvim_set_hl(0, group, highlight)
      end
    end,
  })
end

local setups = { gruvbox = gruvbox, flexoki = flexoki }

local file = vim.fs.normalize("~/.dotfiles/theme")
local name = vim.fn.readfile(file)[1]
local setup = assert(setups[name], ("%s says %q: it takes gruvbox or flexoki"):format(file, tostring(name)))
setup()
vim.cmd.colorscheme(name)
