-- Folds and highlighting from treesitter, for every language with a parser: those below,
-- and those nvim bundles (Lua, C, Markdown, Vim script, ...).
--
--   zc / zo / za  close / open / toggle the fold under the cursor
--   zM / zR       close / open all    zm / zr  one level more / less
--
-- How many levels are open on entry: 'foldlevelstart' (core/options.lua). For a .jsonl
-- file, :Jsonl (core/jsonl.lua).

-- Parsers nvim-treesitter builds: official Tree-sitter and language/tooling orgs only
-- (personal-account parsers such as fish, typst and zsh are left out). To add a language,
-- add its name (the list, with H for highlighting and F for folds: SUPPORTED_LANGUAGES.md
-- in the plugin); the next start builds it.
local installed = {
  "bash",
  "css",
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
  "yaml",
}

local trusted_orgs = {
  ["https://github.com/tree-sitter/"] = true,
  ["https://github.com/tree-sitter-grammars/"] = true,
  ["https://github.com/nix-community/"] = true,
  ["https://github.com/latex-lsp/"] = true,
}

-- nvim-treesitter pins tier-1 parsers to mutable git tags; pin known tags to their
-- peeled commit SHAs so every download is immutable.
local tag_pins = {
  python = {
    tag = "v0.25.0",
    sha = "293fdc02038ee2bf0e2e206711b69c90ac0d413f",
  },
}

-- Follow a transfer directly rather than relying on the old personal URL's redirect.
local moved_urls = {
  ["https://github.com/MichaHoffmann/tree-sitter-hcl"] = "https://github.com/tree-sitter-grammars/tree-sitter-hcl",
}

-- Asserted here as norm_languages only warns about a name it does not know.
for _, lang in ipairs(installed) do
  assert(require("nvim-treesitter.parsers")[lang], "unknown treesitter parser: " .. lang)
end
-- Those above and the parsers they require, as install() and update() expand them.
local wanted = require("nvim-treesitter.config").norm_languages(installed)

local function override_sources()
  local parsers = require("nvim-treesitter.parsers")
  for _, lang in ipairs(wanted) do
    local info = parsers[lang].install_info
    if info then
      info.url = moved_urls[info.url] or info.url
      local pin = tag_pins[lang]
      if pin and info.revision == pin.tag then
        info.revision = pin.sha
      end
    end
  end
end

local function check_sources()
  local parsers = require("nvim-treesitter.parsers")
  for _, lang in ipairs(wanted) do
    local info = parsers[lang].install_info
    if info then
      local rev = info.revision or ""
      if #rev ~= 40 or not rev:match("^%x+$") then
        error(("treesitter parser %q revision %q is not a 40-hex commit SHA"):format(lang, rev))
      end
      local prefix = (info.url or ""):match("^(https://github%.com/[^/]+/)")
      if not (prefix and trusted_orgs[prefix]) then
        error(("treesitter parser %q url %q is not from a trusted org"):format(lang, tostring(info.url)))
      end
    end
  end
end

-- nvim-treesitter reloads its parser table on install/update and fires User TSUpdate so
-- overrides survive the reload. The check is not in the callback: nvim prints an error
-- raised there and the install goes on.
vim.api.nvim_create_autocmd("User", { pattern = "TSUpdate", callback = override_sources })
override_sources()
check_sources()

-- The first start on a machine waits for the builds (tree-sitter, cc, curl, tar). So does
-- the first after an update of the plugin, which works only with the parser revisions it
-- names: install() adds the missing parsers, update() rebuilds those at another revision,
-- and uninstall() removes parsers dropped from the list above.
local treesitter = require("nvim-treesitter")
if not (treesitter.install(installed):wait(300000) and treesitter.update(installed):wait(300000)) then
  error("nvim-treesitter could not build every parser: see :TSLog (it needs tree-sitter: run dotup)")
end

local extra = vim.tbl_filter(function(lang)
  return not vim.list_contains(wanted, lang)
end, treesitter.get_installed())
if #extra > 0 then
  treesitter.uninstall(extra):wait(300000)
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
