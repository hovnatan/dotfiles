-- Shared Rex facts: its bundle id and the grammar of its window titles.
local M = {}

M.BUNDLE_ID = "com.superlogical.rex"

-- The label of the session a window shows, nil for a window that shows none.
-- Rex (1.0.0) titles a session's window "<focused tab's title> - <session
-- label>" and has no setting for it, so a label holding " - " comes back as
-- its last part, and a tab titled "Settings" hides its session:
--   "Review PR - dotfiles"                -> "dotfiles"
--   "(mbp) fish: ~/work - a.b - dotfiles" -> "dotfiles"
--   "Settings - Panes"                    -> nil (the app's settings window)
--   "Rex Diagnostics"                     -> nil
function M.sessionOfTitle(title)
  local tab, session = title:match("^(.*) %- (.+)$")
  if not session or tab == "Settings" or not session:match("%S") then
    return nil
  end
  return session
end

return M
