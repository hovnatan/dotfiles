-- Window-row formatting for hud.lua's window panes:
--   Chrome   strip " - Google Chrome - <profile>" into an Emblem on the icon,
--            strip media alerts ("Audio playing", camera/mic recording) into a
--            trailing status symbol, and mark any window playing audio
--            (chrome_tabs.lua says which)
--   Ghostty  strip leading "🔔 " into a trailing amber bell symbol, strip
--            "(<machine>) " into an Emblem where the machine has a color or a
--            tag where it has none, and unwrap "[<session>]"
--   Rex      cut "<tab's title> - <session>" down to the session, and mark
--            it with its machine as a Ghostty window is, the machine being
--            rex_sessions.lua's to say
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
local rex = require("rex")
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

-- The Emblem of the one machine in `machines`; nil for one with no color, or
-- for several a window may be on, and those in a tag on `tags`.
local function machineMark(machines, tags)
  local emblem = #machines == 1 and MACHINE_EMBLEMS[machines[1]] or nil
  if not emblem and #machines > 0 then
    table.insert(tags, { text = table.concat(machines, " / ") })
  end
  return emblem
end

-- `symbols` is hud_symbols.lua's, which draws a Row's trailing status symbol;
-- `rexSessions` is rex_sessions.lua's.
function M.new(symbols, rexSessions)
  local function newStatus(symbol, tone, text)
    local key = symbols.draw("row-symbol:", symbol, uiTheme.hud.statusSymbolPt, uiTheme.hud.sizes["row-status"])
    return { symbol = key, tone = tone, text = text }
  end
  local STATUSES = {
    bell = newStatus("bell.fill", "amber", "bell"),
    audio = newStatus("speaker.wave.2.fill", nil, "audio"),
    camera = newStatus("video.fill", "red", "recording"),
    mic = newStatus("mic.fill", "red", "recording"),
  }

  -- The Rows of windowd's `allWindows`, built once for every pane that shows
  -- some of them: returns rowsOf(windows), their Rows in the order given.
  local function build(allWindows, appearance)
    local chromeInfo = chromeTabs.describe(allWindows)
    local rowOf = {}
    for _, w in ipairs(allWindows) do
      local title, tags, emblem, status = w.title, {}, nil, nil
      if w.appBundleId == chrome.BUNDLE_ID then
        local info = chromeInfo[w.id]
        title = info.group or info.title
        emblem = info.profile and chromeProfileEmblem(info.profile)
        status = STATUSES[info.media]
      elseif w.appBundleId == ghostty.BUNDLE_ID then
        local machine, bell
        title, machine, bell = ghostty.parseWindowTitle(w.title)
        emblem = machineMark({ machine }, tags)
        if bell then
          status = STATUSES.bell
        end
      elseif w.appBundleId == rex.BUNDLE_ID then
        local session = rex.sessionOfTitle(title)
        if session then
          title = session
          emblem = machineMark(rexSessions.machines(session), tags)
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
      rowOf[w.id] = {
        id = string.format("%d", w.id),
        title = displayTitle,
        detail = detail,
        tags = tags,
        emblem = emblem,
        status = status,
        app = w.appName,
        icon = icon,
        fallbackIcon = fallbackIcon,
      }
    end
    return function(windows)
      local rows = {}
      for i, w in ipairs(windows) do
        rows[i] = rowOf[w.id] or error(string.format("hud_rows: window %d is not one of those built", w.id))
      end
      return rows
    end
  end

  return { build = build }
end

return M
