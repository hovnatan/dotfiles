-- Window-row formatting for hud.lua's window panes:
--   Chrome   strip " - Google Chrome - <profile>" and tag by role/profile
--   Ghostty  strip leading "(<machine>) " and tmux "[<session>]" into tags
--   Slack    strip trailing " - Slack"
--   Zathura  strip folder prefix down to the filename
local chrome = require("chrome")
local chromeTabs = require("chrome_tabs")
local ghostty = require("ghostty")
local hudIcons = require("hud_icons")
local localCfg = require("local_config")

local M = {}

-- The bundle id scripts/macos/build_zathura_app.sh gives the viewer helper.
local ZATHURA_VIEWER = "com.hovnatan.zathura.viewer"
local SLACK_BUNDLE = "com.tinyspeck.slackmacgap"

-- These two alone have a tone; every other tag is neutral.
local CHROME_ROLES = {
  { dir = localCfg.work_chrome_profile, text = "work", tone = "amber" },
  { dir = localCfg.default_chrome_profile, text = "personal", tone = "teal" },
}

-- The tag for the profile suffix of a Chrome window's title: a role's text and
-- tone, or any other profile's own name with no tone.
local function chromeProfileTag(profile)
  for _, role in ipairs(CHROME_ROLES) do
    local name = chrome.profileName(role.dir)
    if name and chrome.profileMatchesTitle(profile, name) then
      return { text = role.text, tone = role.tone }
    end
  end
  return { text = chrome.profileShortName(profile) }
end

function M.build(windows, appearance)
  local chromeGroups = chromeTabs.groupNames(windows)
  local rows = {}
  for _, w in ipairs(windows) do
    local title, tags = w.title, {}
    if w.appBundleId == chrome.BUNDLE_ID then
      local profile
      title, profile = chrome.parseWindowTitle(w.title)
      title = chromeGroups[w.id] or title
      if profile then
        table.insert(tags, chromeProfileTag(profile))
      end
    elseif w.appBundleId == ghostty.BUNDLE_ID then
      local machine, isTmux
      title, machine, isTmux = ghostty.parseWindowTitle(w.title)
      if machine then
        table.insert(tags, { text = machine })
      end
      if isTmux then
        table.insert(tags, { text = "tmux" })
      end
    elseif w.appBundleId == SLACK_BUNDLE then
      title = title:match("^(.+) %- Slack$") or title
    elseif w.appBundleId == ZATHURA_VIEWER then
      -- Zathura titles a window with the document's whole path, of which a
      -- row would show the folders and cut the file's name off.
      title = title:match("^[/~].*/([^/]+)$") or title
    end
    local displayTitle = title ~= "" and title or (w.appName or "(untitled)")
    local detail = ""
    if w.isCurrent then
      table.insert(tags, { text = "current" })
    elseif w.isMinimized then
      detail = "minimized"
    end
    local icon, fallbackIcon = nil, nil
    if w.appBundleId and w.appBundleId ~= "" then
      icon = hudIcons.key(hudIcons.tintedVariant(appearance), w.appBundleId)
      fallbackIcon = hudIcons.key("fallback", w.appBundleId)
    end
    table.insert(rows, {
      id = string.format("%d", w.id),
      title = displayTitle,
      detail = detail,
      current = w.isCurrent or nil,
      tags = tags,
      app = w.appName,
      icon = icon,
      fallbackIcon = fallbackIcon,
    })
  end
  return rows
end

return M
