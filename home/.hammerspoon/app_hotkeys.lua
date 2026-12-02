-- Global app-switching hotkeys (alt+1..4). The Chrome ones focus a specific
-- profile via Chrome's "Profiles" menu, which raises that profile's last
-- window (or opens one only if none exists) -- a --profile-directory
-- relaunch would spawn a new window on every press instead. Menu selection
-- needs the Accessibility permission (requested in init.lua); without it the
-- hotkey still focuses Chrome, just not a specific profile.
local chrome = require("chrome")
local ghostty = require("ghostty")
local cfg = require("local_config")
local shortcuts = require("shortcuts_registry")

-- Chrome's Profiles menu decorates titles ("Person (a@b.io)" for a Local
-- State name of "a@b.io", or "Name" directly). Walking only the Profiles
-- AXMenuBarItem via hs.axuielement takes ~3 ms instead of app:getMenuItems(),
-- which synchronously serializes Chrome's entire menu bar (History, Bookmarks).
local menuTitles = {} -- profile directory -> decorated Profiles menu title

local function findMenuTitle(app, profileDir)
  local name = chrome.profileName(profileDir)
  if not name then
    return nil
  end
  local axApp = hs.axuielement.applicationElement(app)
  local menuBar = axApp and axApp:attributeValue("AXMenuBar")
  for _, menu in ipairs(menuBar and menuBar:attributeValue("AXChildren") or {}) do
    if menu:attributeValue("AXTitle") == "Profiles" then
      local submenu = (menu:attributeValue("AXChildren") or {})[1]
      for _, item in ipairs(submenu and submenu:attributeValue("AXChildren") or {}) do
        local title = item:attributeValue("AXTitle") or ""
        if chrome.profileMatchesTitle(title, name) then
          return title
        end
      end
      return nil
    end
  end
end

-- Cached title first; on a miss (or after a profile rename) walk once more.
local function selectProfile(app, profileDir)
  if menuTitles[profileDir] and app:selectMenuItem({ "Profiles", menuTitles[profileDir] }) then
    return
  end
  menuTitles[profileDir] = nil
  local title = findMenuTitle(app, profileDir)
  if title and app:selectMenuItem({ "Profiles", title }) then
    menuTitles[profileDir] = title
  end
end

local function focusChromeProfile(profileDir)
  local app = chrome.get()
  if not app then
    chrome.open({ profile = profileDir or "Default" })
    return
  end
  app:activate()
  if profileDir then
    selectProfile(app, profileDir)
  end
end

local M = {}

local MOD = { "alt" }
-- An app is focused by its bundle id, or Chrome by a profile directory.
local APPS = {
  { id = "ghostty", key = "1", title = "Ghostty", bundle = ghostty.BUNDLE_ID },
  {
    id = "chrome_work",
    key = "2",
    title = cfg.work_chrome_profile and "Chrome (work)" or "Chrome",
    chromeProfile = cfg.work_chrome_profile,
  },
  { id = "slack", key = "3", title = "Slack", bundle = "com.tinyspeck.slackmacgap" },
  {
    id = "chrome_personal",
    key = "4",
    title = cfg.default_chrome_profile and "Chrome (personal)" or "Chrome",
    chromeProfile = cfg.default_chrome_profile,
  },
}

local function focus(app)
  if app.bundle then
    hs.application.launchOrFocusByBundleID(app.bundle)
  else
    focusChromeProfile(app.chromeProfile)
  end
end

local byId = {}
for _, app in ipairs(APPS) do
  byId[app.id] = app
  shortcuts.bind(MOD, app.key, { group = "Apps", desc = app.title }, function()
    focus(app)
  end)
end

function M.list()
  local out = {}
  for _, app in ipairs(APPS) do
    table.insert(out, {
      id = app.id,
      title = app.title,
      shortcut = shortcuts.formatCombo(MOD, app.key),
    })
  end
  return out
end

function M.focus(id)
  local app = byId[id]
  if not app then
    error("app_hotkeys.focus: unknown app id " .. tostring(id))
  end
  focus(app)
end

return M
