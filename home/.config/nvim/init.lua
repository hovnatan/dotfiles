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
