-- The Tiles of the HUD's Rail, top to bottom, each with its icon: its app's
-- own for a Tile of one app's windows, an SF Symbol for the others, drawn by
-- `symbols` (hud_symbols.lua).
--
--   local rail = require("hud_rail").new(fail, symbols)
--   rail.tiles({ eye = eye_breaks.status(), mic = mic_mute.status(),
--     windowLists = { { pane =, key =, name =, bundle = }, ... },
--     notifications = 2, appearance = "dark" })
local hudIcons = require("hud_icons")
local uiTheme = require("ui_theme")

local M = {}

local SYMBOLS = { "eye", "mic", "mic.slash", "macwindow", "macwindow.on.rectangle", "bell", "keyboard" }

function M.new(fail, symbols)
  local keys = {}
  for _, name in ipairs(SYMBOLS) do
    keys[name] = symbols.draw("symbol:", name, uiTheme.hud.symbolPt, uiTheme.hud.sizes["tile-icon"])
  end

  local function symbol(name)
    return keys[name] or fail("the rail draws no symbol named " .. name)
  end

  local function eyeBreakTile(st)
    local tile = { id = "eye_breaks", pane = "eye_breaks", key = "b", symbol = symbol("eye") }
    if st.stopped then
      tile.title, tile.sub, tile.badge, tile.badgeTone = "Eye Break Stopped", "Reload Hammerspoon", "OFF", "red"
    elseif st.due then
      tile.title, tile.badge = "Eye Break", st.title
      tile.badgeTone = st.dueTone or fail("eye_breaks.status() names no tone for its due " .. st.due .. " break")
    elseif st.snoozed then
      tile.title = "Break Snoozed"
      tile.badge, tile.badgeTone = st.snoozed, "red"
    else
      tile.title, tile.badge = "Eye Break", st.title
    end
    if not st.stopped then
      tile.quick = { key = "e", action = "eye_break_due" }
    end
    return tile
  end

  -- `count` is nil where the banners could not be read.
  local function notificationTile(count)
    local tile = {
      id = "clear_notifications",
      actionId = "clear_notifications",
      key = "n",
      title = "Clear Notifications",
      symbol = symbol("bell"),
    }
    if count == nil then
      tile.badge = "?"
    elseif count > 0 then
      tile.badge, tile.badgeTone = count, "red"
    end
    return tile
  end

  local function tiles(s)
    local rail = {}
    for _, l in ipairs(s.windowLists) do
      -- The symbol stands in where the app has no icon, or there is no app.
      local tile = { id = l.pane, pane = l.pane, key = l.key, title = l.name, symbol = symbol("macwindow") }
      if l.bundle then
        tile.icon = hudIcons.key(s.appearance, l.bundle)
        tile.fallbackIcon = hudIcons.key("fallback", l.bundle)
      end
      table.insert(rail, tile)
    end
    table.insert(rail, {
      id = "all_windows",
      pane = "all_windows",
      key = "a",
      title = "All Windows",
      symbol = symbol("macwindow.on.rectangle"),
    })
    local eye = eyeBreakTile(s.eye)
    -- The page draws a divider above it.
    eye.groupStart = true
    table.insert(rail, eye)
    table.insert(rail, {
      id = "mic_mute",
      actionId = "mic_mute",
      key = "m",
      title = "Microphone",
      sub = s.mic.device,
      badge = s.mic.muted and "muted" or "live",
      symbol = symbol(s.mic.muted and "mic.slash" or "mic"),
    })
    table.insert(rail, notificationTile(s.notifications))
    table.insert(rail, {
      id = "shortcuts",
      pane = "shortcuts",
      key = "/",
      title = "Shortcuts",
      symbol = symbol("keyboard"),
    })
    return rail
  end

  return { tiles = tiles }
end

return M
