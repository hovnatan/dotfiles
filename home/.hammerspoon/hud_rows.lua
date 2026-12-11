-- Window-row formatting for hud.lua's window panes:
--   Chrome   strip " - Google Chrome - <profile>" into an Emblem on the icon
--   Ghostty  strip leading "(<machine>) " into an Emblem where the machine
--            has a color, a tag where it has none, and unwrap "[<session>]"
--   Slack    strip trailing " - Slack"
--   Zathura  strip folder prefix down to the filename
--
-- A machine's color is this Mac's to give, in the machine-private config
-- (local_config.lua says how it loads), by Machine name:
--   return { machine_colors = { ["vm"] = "#ff9f0a" } }  -- optional
local chrome = require("chrome")
local chromeTabs = require("chrome_tabs")
local ghostty = require("ghostty")
local hudIcons = require("hud_icons")
local localCfg = require("local_config")
local slack = require("slack")
local uiTheme = require("ui_theme")

local M = {}

-- The bundle id scripts/macos/build_zathura_app.sh gives the viewer helper.
local ZATHURA_VIEWER = "com.hovnatan.zathura.viewer"

local function newEmblem(text, color)
  return { text = text, color = color, ink = uiTheme.inkOn(color) }
end

-- The Emblem for the profile suffix of a Chrome window's title: a role's
-- label, or any other profile's own name, on the profile's own color, gray
-- where it has none.
local function chromeProfileEmblem(profile)
  local dir, color = chrome.profileOfTitle(profile)
  local role = dir
    and (dir == localCfg.work_chrome_profile and "work" or dir == localCfg.default_chrome_profile and "personal")
  color = color or uiTheme.pill.fills.muted
  return newEmblem(role or chrome.profileShortName(profile), color)
end

local MACHINE_EMBLEMS = {}
for machine, color in pairs(localCfg.machine_colors or {}) do
  local ok, emblem = pcall(newEmblem, machine, color)
  if not ok then
    error(string.format('hud_rows: machine_colors["%s"] in ~/.hammerspoon/local_hammerspoon.lua: %s', machine, emblem))
  end
  MACHINE_EMBLEMS[machine] = emblem
end

function M.build(windows, appearance)
  local chromeGroups = chromeTabs.groupNames(windows)
  local rows = {}
  for _, w in ipairs(windows) do
    local title, tags, emblem = w.title, {}, nil
    if w.appBundleId == chrome.BUNDLE_ID then
      local profile
      title, profile = chrome.parseWindowTitle(w.title)
      title = chromeGroups[w.id] or title
      emblem = profile and chromeProfileEmblem(profile)
    elseif w.appBundleId == ghostty.BUNDLE_ID then
      local machine
      title, machine = ghostty.parseWindowTitle(w.title)
      emblem = machine and MACHINE_EMBLEMS[machine]
      if machine and not emblem then
        table.insert(tags, { text = machine })
      end
    elseif w.appBundleId == slack.BUNDLE_ID then
      title = title:match("^(.+) %- Slack$") or title
    elseif w.appBundleId == ZATHURA_VIEWER then
      -- Zathura titles a window with the document's whole path, of which a
      -- row would show the folders and cut the file's name off.
      title = title:match("^[/~].*/([^/]+)$") or title
    end
    local displayTitle = title ~= "" and title or (w.appName or "(untitled)")
    local detail = w.isMinimized and "minimized" or ""
    local icon, fallbackIcon = nil, nil
    if w.appBundleId and w.appBundleId ~= "" then
      icon = hudIcons.key(appearance, w.appBundleId)
      fallbackIcon = hudIcons.key("fallback", w.appBundleId)
    end
    table.insert(rows, {
      id = string.format("%d", w.id),
      title = displayTitle,
      detail = detail,
      tags = tags,
      emblem = emblem,
      app = w.appName,
      icon = icon,
      fallbackIcon = fallbackIcon,
    })
  end
  return rows
end

return M
