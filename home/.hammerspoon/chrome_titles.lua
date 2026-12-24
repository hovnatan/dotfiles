-- The title and profile of each Chrome window, for the HUD. Chrome gives a
-- window an empty title at times, for minutes on end (seen 2026-12-16, in full
-- screen, cause unknown): one seen with a title before keeps that one.
local chrome = require("chrome")

local M = {}

-- windowd's window id -> { title, profile (or nil) }, as last seen with a title.
local lastSeen = {}

-- Each of windowd's Chrome `windows` by id: its title and profile suffix (or
-- nil) as chrome.parseWindowTitle reads them. A window no longer listed is
-- forgotten, unless windowd is still finding windows.
function M.describe(windows)
  local described = {}
  local seen = windows.searching and lastSeen or {}
  for _, w in ipairs(windows) do
    if w.appBundleId == chrome.BUNDLE_ID then
      -- What windowd has for a window with no title is the app's name.
      if w.title == "" or w.title == w.appName then
        seen[w.id] = lastSeen[w.id]
      else
        local title, profile = chrome.parseWindowTitle(w.title)
        seen[w.id] = { title = title, profile = profile }
      end
      described[w.id] = seen[w.id] or { title = w.title }
    end
  end
  lastSeen = seen
  return described
end

return M
