-- Window-row formatting for hud.lua's App windows and All windows panes:
--   Chrome   strip " - Google Chrome - <profile>" and tag by role/profile
--   Ghostty  strip leading "(<machine>) " and tag by machine (local green,
--            remote deterministic across amber / purple / blue)
--   Zathura  strip folder prefix down to the filename
local chrome = require("chrome")
local ghostty = require("ghostty")
local localCfg = require("local_config")

local M = {}

-- The bundle id scripts/macos/build_zathura_app.sh gives Helpers/Zathura.app.
local ZATHURA_VIEWER = "com.hovnatan.zathura.viewer"

-- Chrome profiles tagged by role; any other shows under its own name.
local CHROME_ROLES = {
  { dir = localCfg.work_chrome_profile, text = "Work", tone = "amber" },
  { dir = localCfg.default_chrome_profile, text = "Personal", tone = "green" },
}

-- Tones reserved for remote Ghostty hosts: green stays local-only and red
-- stays for alerts/live mic/overdue breaks.
local REMOTE_TONES = { "amber", "purple", "blue" }

local MACHINE_NAME_SCRIPT = os.getenv("HOME") .. "/.dotfiles/scripts/machine_name.sh"

local function readLocalMachine(fail)
  local out, _, _, rc = hs.execute(MACHINE_NAME_SCRIPT .. " 2>&1")
  local trimmed = out:match("^%s*(.-)%s*$")
  if rc ~= 0 or trimmed == "" then
    fail(string.format("reading machine name failed (exit %s): %s", tostring(rc), trimmed))
  end
  return trimmed
end

function M.machineTone(machine, localMachine)
  if machine == localMachine then
    return "green"
  end
  local h = 0
  for i = 1, #machine do
    h = (h * 31 + machine:byte(i)) % 2147483647
  end
  return REMOTE_TONES[(h % #REMOTE_TONES) + 1]
end

-- The tag { text, tone } for the profile suffix of a Chrome window's title.
local function chromeProfileTag(profile)
  for _, role in ipairs(CHROME_ROLES) do
    local name = chrome.profileName(role.dir)
    if name and chrome.profileMatchesTitle(profile, name) then
      return { text = role.text, tone = role.tone }
    end
  end
  return { text = chrome.profileShortName(profile), tone = "purple" }
end

function M.new(fail)
  local localMachine = readLocalMachine(fail)
  local R = {}

  function R.build(windows, appearance)
    local rows = {}
    for i, w in ipairs(windows) do
      local title, tag = w.title, nil
      if w.appBundleId == chrome.BUNDLE_ID then
        local profile
        title, profile = chrome.parseWindowTitle(w.title)
        tag = profile and chromeProfileTag(profile)
      elseif w.appBundleId == ghostty.BUNDLE_ID then
        local machine
        title, machine = ghostty.parseWindowTitle(w.title)
        tag = machine and { text = machine, tone = M.machineTone(machine, localMachine) }
      elseif w.appBundleId == ZATHURA_VIEWER then
        -- Zathura titles a window with the document's whole path, of which a
        -- row would show the folders and cut the file's name off.
        title = title:match("^[/~].*/([^/]+)$") or title
      end
      local displayTitle = title ~= "" and title or (w.appName or "(untitled)")
      local detail = ""
      if i == 1 then
        detail = "current"
      elseif w.isMinimized then
        detail = "minimized"
      end
      local icon = nil
      if w.appBundleId and w.appBundleId ~= "" then
        icon = appearance .. ":" .. w.appBundleId
      end
      table.insert(rows, {
        id = string.format("%d", w.id),
        title = displayTitle,
        detail = detail,
        tag = tag,
        icon = icon,
      })
    end
    return rows
  end

  return R
end

return M
