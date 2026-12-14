vim.g.loaded_gzip = 1
vim.g.loaded_netrwPlugin = 1
vim.g.loaded_spellfile_plugin = 1
vim.g.loaded_tarPlugin = 1
-- No remote plugins here, so no provider hosts to look for. nixpkgs' nvim
-- wrapper passed these on the command line; nix/neovim.nix has no wrapper.
vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_python3_provider = 0
vim.g.loaded_ruby_provider = 0

vim.opt.compatible = false
vim.opt.hidden = true
vim.opt.backspace = "indent,eol,start"
-- vim.opt.t_Co = 256
vim.opt.tabstop = 2
vim.opt.shiftwidth = 2
vim.opt.softtabstop = 2
vim.opt.expandtab = true
vim.opt.scrolloff = 5
-- Match tmux copy-mode's 5-line wheel step (keys.conf); Ghostty sends 1 event per notch.
vim.opt.mousescroll = "ver:5"
vim.opt.smartindent = true
vim.opt.showmatch = true
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.wildignorecase = true
-- No showbreak (it was "↪ " until 2026-11-13): with breakindent below, a
-- wrapped line already starts at its parent's indent, so the arrow said
-- nothing that space did not.
-- Past the end of the buffer, blank lines instead of a column of "~": empty
-- space says "no more lines" as well.
vim.opt.fillchars:append({ eob = " " })
vim.opt.ls = 2
vim.opt.title = true
-- "nvim: <file name>", and " +" while it has unsaved changes, e.g.
-- "nvim: options.lua +"; an unnamed buffer reads "nvim: [No Name]" (%t does
-- both). Not %M: it also marks a buffer that cannot be edited with "-", so
-- Neogit's status read "nvim: NeogitStatus -" in the tmux bar (until
-- 2026-11-13), a flag about nothing you can act on.
local title = "nvim: %t%{&modified ? ' +' : ''}"
-- The title leads with the machine nvim runs on, as the fish and zsh titles
-- do, "(<machine>) nvim: ...": nvim's own title replaces theirs, so without
-- it a remote nvim tab read like one on this machine. The name is what
-- scripts/machine_name.sh prints, asked once here; a name it refuses stops
-- this file with its message. Not inside tmux: there the title names the
-- window in the bar, every window there is on this machine, and tmux's
-- set-titles-string (with its own lead) titles the terminal.
if not vim.env.TMUX then
  local asked = vim.system({ vim.fn.expand("~/.dotfiles/scripts/machine_name.sh") }, { text = true }):wait()
  if asked.code ~= 0 then
    error("the title has no machine to lead with: " .. vim.trim(asked.stderr))
  end
  title = "(" .. vim.trim(asked.stdout) .. ") " .. title
end
vim.opt.titlestring = title
vim.opt.ruler = true
-- The default statusline renders this, so the total line count needs no
-- custom statusline: "123/4567,12" (line/total,column). No %P: the total
-- already says how far through the file you are. The one %-20( group does
-- two jobs: in the statusline it pads, so the left edge holds still as the
-- numbers change length; where there is no statusline (a focused float
-- draws the ruler in the command line) it sets the ruler's width. Keep it
-- as a leading %-NN( with no dot: "%-18.(" is not read as a width, and the
-- 17-column default cut the line number off, "<8/236,1".
vim.opt.rulerformat = "%-20(%l/%L,%c%V%)"
vim.opt.number = true
vim.opt.showcmd = true
vim.opt.ttyfast = true
vim.opt.startofline = false
vim.opt.shortmess = "atIF"
vim.opt.modeline = true
vim.opt.modelines = 3
vim.opt.whichwrap = "b,s,<,>,[,],h,l"
-- Soft wrap on: long lines break at a word boundary (linebreak), not
-- mid-word, and continuation rows keep the line's indent (breakindent).
-- ,uw turns it off for the current window (core/plugins.lua).
vim.opt.wrap = true
vim.opt.linebreak = true
vim.opt.breakindent = true
vim.opt.visualbell = false
vim.opt.iskeyword = "@,48-57,_,192-255"
vim.opt.isfname = vim.opt.isfname - "="
vim.opt.matchpairs = vim.opt.matchpairs + "<:>"
vim.opt.wildmenu = true
vim.opt.lazyredraw = false
vim.opt.diffopt = "vertical,filler,internal,algorithm:histogram,indent-heuristic"
vim.opt.splitbelow = true
vim.opt.splitright = true
vim.opt.foldcolumn = "0"
vim.opt.foldenable = true
vim.opt.foldlevel = 99
vim.opt.foldlevelstart = 99
vim.opt.viewoptions = vim.opt.viewoptions - "options"
vim.opt.inccommand = "nosplit"
vim.opt.cursorline = true
vim.opt.wrapscan = true
vim.opt.switchbuf = "usetab"
vim.opt.listchars = "tab:▸\\ ,eol:¬"
vim.opt.history = 200
vim.opt.undofile = true
vim.opt.undolevels = 1000
vim.opt.undoreload = 10000
-- The guide one column past the buffer's own wrap width ('textwidth'), and
-- none where it has none (0): Neogit, help, terminals. A fixed "88" until
-- 2026-11-13 drew a full-height stripe through every buffer. The widths are
-- set per filetype in core/autocmd.lua: prose 90, commit messages 72,
-- Python 88 (ruff's line length).
vim.opt.colorcolumn = "+1"
vim.opt.backup = false
vim.opt.writebackup = false
vim.opt.cmdheight = 1
vim.opt.signcolumn = "yes:1"
vim.opt.conceallevel = 0
vim.opt.fixendofline = true
vim.opt.completeopt = "menuone,noselect"
vim.opt.timeoutlen = 1000

vim.o.spelllang = "en_us"
-- zg adds to the hunspell personal word list in ~/.dotfiles-private, linked
-- here by scripts/setup_user_symlinks.sh, so nvim and hunspell (Claude Code's
-- spellcheck) share one list. Plain words only: nvim cannot read hunspell's
-- "word/dog" affix hints, and hunspell cannot read zw's "word/!". Without the
-- clone, zg starts a local file here, which the installer flags once the
-- clone arrives.
vim.o.spellfile = vim.fn.stdpath("data") .. "/spell/en.utf-8.add"

-- nvim reads only the compiled .spl and rebuilds it on zg alone, so words
-- arriving any other way (a dotup pull, a hunspell save, a fresh machine)
-- would stay flagged. Rebuild at startup when the list is newer: two stats,
-- and a few ms of mkspell for ~100 words.
local add_stat = vim.uv.fs_stat(vim.o.spellfile)
if add_stat then
  local spl_stat = vim.uv.fs_stat(vim.o.spellfile .. ".spl")
  if not spl_stat or spl_stat.mtime.sec <= add_stat.mtime.sec then
    vim.cmd("silent mkspell! " .. vim.fn.fnameescape(vim.o.spellfile))
  end
end
vim.opt.spelloptions = "camel"

vim.o.clipboard = "unnamedplus"

-- A headless Linux box (ssh, docker exec, sudo -i) has no clipboard tool, so
-- every yank failed with "clipboard: No provider". nvim's own OSC 52 fallback
-- stays off while 'clipboard' is set (provider/clipboard.vim), so opt in here:
-- yanks travel as OSC 52 through the pty (and any local tmux, set-clipboard
-- on) to Ghostty, which writes the Mac clipboard.
--   remote nvim -yy-> OSC 52 -> ssh -> [local tmux] -> terminal -> Mac clipboard
-- The gate mirrors the env half of that file's probe: mac has pbcopy, a
-- display has xclip/wl-copy, tmux has its own provider (load-buffer -w).
-- Paste stays local: an OSC 52 read waits on the terminal's answer (Ghostty
-- asks first: its default clipboard-read = ask); p puts the last yank from
-- this cache, Cmd+V pastes the Mac clipboard.
-- Both registers send to "+", as pbcopy does: the Mac has no primary selection.
local has_native_clipboard = vim.fn.has("mac") == 1 or vim.env.DISPLAY or vim.env.WAYLAND_DISPLAY or vim.env.TMUX
if not has_native_clipboard then
  local send = require("vim.ui.clipboard.osc52").copy("+")
  local last_yank = { {}, "v" }
  local function copy(lines, regtype)
    last_yank = { lines, regtype }
    send(lines)
  end
  local function paste()
    return last_yank
  end
  vim.g.clipboard = {
    name = "OSC 52 copy, local paste",
    copy = { ["+"] = copy, ["*"] = copy },
    paste = { ["+"] = paste, ["*"] = paste },
  }
end

vim.opt.exrc = true

-- Command-line completion in a popup menu, matched fuzzily. The first <Tab>
-- already inserts the top match (:neo<Tab> -> :Neogit) and further <Tab>s
-- cycle; lastused lists the most recent buffer first for :b. (Moved here
-- from the plugin-free core/picker.lua when snacks' picker took over
-- <space>f / <space>b.)
vim.o.wildmode = "full:lastused"
vim.o.wildoptions = "pum,fuzzy"
