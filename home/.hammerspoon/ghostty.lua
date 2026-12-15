-- Shared Ghostty facts: its bundle id and the grammar of its window titles.
local M = {}

M.BUNDLE_ID = "com.mitchellh.ghostty"

local BELL = "\240\159\148\148" -- U+1F514, which Ghostty puts before a title on a bell

-- A window title split into its body (unwrapping tmux's "[<session>]" brackets),
-- leading machine name and whether Ghostty prefixed a bell. The name is
-- scripts/machine_name.sh's, one word of its charset. No title of this repo
-- leads with it since 2026-12-15; a machine not updated since still sends it:
--   "(mbp) [eye-breaks]"    -> "eye-breaks", "mbp", false
--   "🔔 (vm) [bench]"       -> "bench", "vm", true
--   "(vm) fish: ~/work"     -> "fish: ~/work", "vm", false
--   "[vm/api]"              -> "vm/api", nil, false
function M.parseWindowTitle(title)
  local body, bell = title, false
  local afterBell = title:match("^" .. BELL .. "%s+(%S.*)$")
  if afterBell then
    body, bell = afterBell, true
  end
  local machine, rest = body:match("^%(([A-Za-z0-9._%-]+)%)%s+(%S.*)$")
  if machine then
    body = rest
  end
  local session = body:match("^%[([^%[%]]+)%]$")
  if session and session:match("%S") then
    return session, machine, bell
  end
  return body, machine, bell
end

return M
