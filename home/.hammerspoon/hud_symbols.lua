-- The SF Symbols of the HUD's page. A symbol is drawn once, as a mask that the
-- page fills with the colour of the text beside it (scripts/macos/sf_symbols.m).
--
--   local symbols = require("hud_symbols").new(fail, log)
--   symbols.draw("symbol:", "eye", 17, 28)  -> "symbol:eye", its key in
--   symbols.urls  -> { ["symbol:eye"] = "data:image/png;base64,...", ... }
local M = {}

function M.new(fail, log)
  local ok, sfSymbols = pcall(require, "sf_symbols")
  if not ok then
    fail(
      string.format(
        "sf_symbols is not built (%s); run ~/.dotfiles/scripts/macos/build_hs_modules.sh",
        tostring(sfSymbols)
      )
    )
  end
  local urls = {}

  -- `prefix` names the size: one name drawn at two sizes needs two prefixes.
  local function draw(prefix, name, pt, box)
    local key = prefix .. name
    urls[key] = sfSymbols.mask(name, pt, box)
    log("symbols: drew %s", key)
    return key
  end

  return { urls = urls, draw = draw }
end

return M
