-- Restored from git history (d9d3703e^) without its lazy.nvim setup
-- (lua/modules/, ~48 plugins). The few plugins now in use are listed in
-- core/plugins.lua and pinned by nvim-pack-lock.json.
-- core/ is written for nvim 0.13: on an older one it fails later and less
-- clearly.
if vim.fn.has("nvim-0.13") == 0 then
  error("this config needs nvim 0.13 or later: run dotup")
end
require("core.utils")
require("core.options")
require("core.keymaps")
require("core.autocmd")
require("core.format")
require("core.plugins")
require("core.treesitter")
require("core.fold_marks")
require("core.jsonl")
