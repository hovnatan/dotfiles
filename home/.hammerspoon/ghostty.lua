-- Shared Ghostty facts: its bundle id and the grammar of its window titles.
local M = {}

M.BUNDLE_ID = "com.mitchellh.ghostty"

local BELL = "\240\159\148\148" -- U+1F514, which Ghostty puts before a title on a bell

-- A window title split into its body (unwrapping tmux's "[<session>]" brackets,
-- keeping any bell prefix) and leading machine name. The name is
-- scripts/machine_name.sh's, one word of its charset, which the tmux, fish,
-- zsh, nvim and agy titles put in front:
--   "(mbp) [eye-breaks]"    -> "eye-breaks", "mbp"
--   "🔔 (vm) [bench]"       -> "🔔 bench", "vm"
--   "(vm) fish: ~/work"     -> "fish: ~/work", "vm"
--   "[vm/api]"              -> "vm/api", nil
function M.parseWindowTitle(title)
  local bell = title:match("^" .. BELL .. "%s+") or ""
  local body = title:sub(#bell + 1)
  local machine, rest = body:match("^%(([A-Za-z0-9._%-]+)%)%s+(%S.*)$")
  if machine then
    body = rest
  end
  local session = body:match("^%[([^%[%]]+)%]$")
  if session and session:match("%S") then
    return bell .. session, machine
  end
  return bell .. body, machine
end

return M
