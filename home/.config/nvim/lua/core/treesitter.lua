-- Folds and highlighting from treesitter, for every language with a parser: those below,
-- and those nvim bundles (Lua, C, Markdown, Vim script, ...).
--
--   zc / zo / za  close / open / toggle the fold under the cursor
--   zM / zR       close / open all    zm / zr  one level more / less
--
-- All open on entry (foldlevelstart=99, core/options.lua). For a .jsonl file, :Jsonl
-- (core/jsonl.lua).

-- Parsers nvim-treesitter builds. To add a language, add its name (the list, with H for
-- highlighting and F for folds: SUPPORTED_LANGUAGES.md in the plugin); the next start
-- builds it.
local installed = {
  "bash",
  "css",
  "fish",
  "html",
  "javascript",
  "json",
  "latex",
  "make",
  "nix",
  "python",
  "rust",
  "terraform",
  "toml",
  "tsx",
  "typescript",
  "typst",
  "yaml",
  "zsh",
}

-- The first start on a machine waits for the builds (tree-sitter, cc, curl, tar). So does
-- the first after an update of the plugin, which works only with the parser revisions it
-- names: install() adds the missing parsers, update() rebuilds those at another revision.
local treesitter = require("nvim-treesitter")
if not (treesitter.install(installed):wait(300000) and treesitter.update(installed):wait(300000)) then
  error("nvim-treesitter could not build every parser: see :TSLog (it needs tree-sitter: run dotup)")
end

-- Markdown too, not the ftplugin's g:markdown_folding: it finds headings by regex and
-- skips code by vim syntax groups, which are off under treesitter highlighting, so a
-- "# comment" in a bash block began a fold.
vim.api.nvim_create_autocmd("FileType", {
  callback = function(ev)
    local language = vim.treesitter.language.get_lang(ev.match)
    if not (language and vim.treesitter.language.add(language)) then
      return
    end
    vim.treesitter.start()
    vim.wo[0][0].foldmethod = "expr"
    vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
  end,
})
