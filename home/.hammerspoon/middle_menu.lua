-- Middle-click two-pane HUD anchored with the pre-selected row directly under
-- the click point (so middle-click + left-click with no movement flips windows,
-- while a short move left hits the Eye breaks tile):
--
--                          [ Ghostty Windows        3 windows ]
--                          [   current window                 ]
--   [ Break in 12m     ]   [ > * previous window (click here) ]
--   [ Mic: Live        ]   [   older window                   ]
--   [ App windows    3 ]   [                                  ]
--   [ All windows   14 ]   [                                  ]
--   [ Apps        ⌥1-5 ]   [                                  ]
--   [ Clear notif    2 ]
--   [ Shortcuts     ⌥/ ]
--
-- Trigger rules (every app, browsers included):
--   Plain middle-click: opens the HUD on mouse-up (or dismisses it if open).
--   Option+middle-click: strips Option and passes a native middle-click
--                        through to the app (open link in tab, close tab,
--                        terminal paste).
--   Other modified middle-clicks: pass through untouched.
--
-- The panel lifecycle is panel.lua's.
local alttabMod = require("alttab")
local appHotkeys = require("app_hotkeys")
local clearNotif = require("clear_notifications")
local eyeBreaks = require("eye_breaks")
local micMute = require("mic_mute")
local panel = require("panel")
local shortcuts = require("shortcuts_registry")

local M = {}

local TYPES = hs.eventtap.event.types
local BUTTON = hs.eventtap.event.properties.mouseEventButtonNumber
local MIDDLE = 2

-- Pixels, for both the page's CSS (render() sets them) and the placement
-- here.
local SIZES = {
  ["shell-pad"] = 2,
  ["rail-w"] = 216,
  gap = 14,
  ["pane-border"] = 1,
  header = 36,
  ["body-pad"] = 6,
  row = 44,
  ["pane-h"] = 420,
}
local PANE_W = 420
-- Pixels from the pane's left edge to the pointer: inside the pre-selected row on
-- the right pane so middle-click + left-click (no mouse movement) flips windows,
-- while shifting the left rail down so its top tile sits level with it.
local POINTER_INSET = 40
local FIRST_TILE_MID = 25
local RAIL_H = 392
local PANEL_W = 2 * SIZES["shell-pad"] + SIZES["rail-w"] + SIZES.gap + PANE_W
local SCREEN_MARGIN = 8
local AX_SECONDS = 0.2

-- Per-app default right pane overrides (bundle ID -> pane ID). Apps not listed
-- default to "app_windows" when they have >= 2 windows, else "all_windows".
local APP_DEFAULTS = {
  ["com.mitchellh.ghostty"] = "app_windows",
}

-- Eye-break choices after which the app in front gets the keyboard back; the
-- others bring up the break screen.
local EYE_GIVE_BACK = { snooze = true, long_snooze = true, cancel = true }

local log
log, M.logDir = require("event_log").new("middle_menu", { console = false })
local fail, guarded = require("failure").new("middle_menu", log)
local altTab = alttabMod.new(fail)

local SYSTEM = hs.axuielement.systemWideElement()

local function clamp(v, lo, hi)
  return math.max(lo, math.min(v, hi))
end

local state = {
  listTimer = nil,
  -- Mouse gesture state: nil | "open_on_up" | "close_on_up" | "strip_alt"
  mouseMode = nil,
  targetApp = nil,
}

-- Identify the application under `pos` via AX (bounded by AX_SECONDS so a hung
-- app never stalls the event tap). Returns app, err.
local function appAtPoint(pos)
  SYSTEM:setTimeout(AX_SECONDS)
  local ok, element, err = pcall(SYSTEM.elementAtPosition, SYSTEM, pos.x, pos.y)
  SYSTEM:setTimeout(0)
  if not ok then
    return nil, tostring(element)
  end
  if not element then
    return nil, tostring(err)
  end
  local pid = element:pid()
  return pid and hs.application.applicationForPID(pid) or nil, nil
end

local function buildWindowRows(windows, showAppName)
  local rows = {}
  for i, w in ipairs(windows) do
    local detail
    if showAppName then
      detail = (w.appName or w.appBundleId or "") .. (w.isMinimized and " (minimized)" or "")
    elseif i == 1 then
      detail = "current"
    elseif w.isMinimized then
      detail = "minimized"
    else
      detail = ""
    end
    table.insert(rows, {
      id = string.format("%d", w.id),
      title = w.title ~= "" and w.title or (w.appName or "(untitled)"),
      detail = detail,
    })
  end
  return rows
end

local function eyeBreakTile(st)
  local tile = { id = "eye_breaks", pane = "eye_breaks" }
  if st.stopped then
    tile.label, tile.sub, tile.dot, tile.tone = "Eye breaks stopped", "Reload Hammerspoon", "red", "red"
  elseif st.due then
    local tone = st.due == "long" and "purple" or "red"
    tile.label = st.due == "long" and "Long break due" or "Eye break due"
    tile.sub, tile.dot, tile.tone, tile.badge, tile.badgeTone = "Click to start", tone, tone, st.title, tone
    tile.actionId = "eye_break_due"
  elseif st.snoozed then
    tile.label, tile.sub, tile.dot = "Break snoozed", st.snoozed .. " left", "amber"
    tile.badge, tile.badgeTone = st.snoozed, "amber"
  else
    tile.label, tile.sub, tile.dot, tile.badge = "Eye breaks", "Next in " .. st.title, "green", st.title
  end
  return tile
end

local function eyeBreakPane(st)
  local rows = {}
  if st.due then
    table.insert(rows, {
      id = "due",
      title = st.due == "long" and "Start due long break" or "Start due break",
      detail = st.due == "long" and st.longWhen or st.shortWhen,
      badge = shortcuts.keysFor("eye_break_due"),
    })
  end
  local details = { short = "Short: " .. st.shortWhen, long = "Long: " .. st.longWhen }
  for _, a in ipairs(st.actions) do
    table.insert(rows, { id = a.id, title = a.title, detail = details[a.id], disabled = a.disabled })
  end
  return { kind = "list", title = "Eye Breaks", hint = st.title, selected = 0, rows = rows }
end

local function notificationCount()
  local ok, banners = pcall(clearNotif.bannersIfRunning)
  if not ok then
    log("clear_notifications.bannersIfRunning failed: %s", tostring(banners))
    return nil
  end
  return banners and #banners or 0
end

local function buildPayload(targetApp)
  local targetBundle = targetApp and targetApp:bundleID() or nil
  local targetName = targetApp and targetApp:name() or "Current app"

  local allWindows = altTab.allWindows()
  local appWindows = targetBundle and alttabMod.ofApp(allWindows, targetBundle) or {}

  local mic = micMute.status()
  local notifCount = notificationCount()
  local eye = eyeBreaks.status()

  local apps = appHotkeys.list()
  local pinnedApps = {}
  for _, a in ipairs(apps) do
    table.insert(pinnedApps, { id = a.id, title = a.title, badge = a.shortcut })
  end
  local appKeys = apps[1].shortcut .. "–" .. apps[#apps].shortcut
  local shortcutKeys = shortcuts.keysFor("shortcuts")

  local shortcutGroups = shortcuts.list()
  local shortcutTotal = 0
  for _, g in ipairs(shortcutGroups) do
    shortcutTotal = shortcutTotal + #g.items
  end

  local rail = {
    eyeBreakTile(eye),
    {
      id = "mic_mute",
      actionId = "mic_mute",
      label = mic.muted and "Mic: Muted" or "Mic: Live",
      sub = mic.device,
      dot = mic.muted and "off" or "red",
      tone = not mic.muted and "red" or nil,
      badge = mic.muted and "MUTE" or "LIVE",
      badgeTone = not mic.muted and "red" or nil,
    },
    {
      id = "app_windows",
      pane = "app_windows",
      label = targetName,
      sub = "App windows",
      badge = #appWindows,
    },
    {
      id = "all_windows",
      pane = "all_windows",
      label = "All windows",
      sub = "Recent (AltTab)",
      badge = #allWindows,
    },
    {
      id = "apps",
      pane = "apps",
      label = "Apps",
      sub = "Pinned switcher",
      badge = appKeys,
    },
    {
      id = "clear_notifications",
      actionId = "clear_notifications",
      label = "Clear notifications",
      sub = notifCount == 0 and "None on screen" or "Dismiss banners",
      dot = (notifCount and notifCount > 0) and "amber" or nil,
      badge = notifCount ~= nil and notifCount or "?",
      badgeTone = (notifCount and notifCount > 0) and "amber" or nil,
    },
    {
      id = "shortcuts",
      pane = "shortcuts",
      label = "Shortcuts",
      sub = tostring(shortcutTotal) .. " active",
      badge = shortcutKeys,
    },
  }

  local panes = {
    app_windows = {
      kind = "list",
      title = targetName .. " Windows",
      hint = tostring(#appWindows) .. (#appWindows == 1 and " window" or " windows"),
      empty = "No windows for " .. targetName,
      selected = #appWindows >= 2 and 1 or 0,
      rows = buildWindowRows(appWindows, false),
    },
    all_windows = {
      kind = "list",
      title = "All Windows",
      hint = tostring(#allWindows) .. " recent",
      empty = "No windows listed by AltTab",
      selected = #allWindows >= 2 and 1 or 0,
      rows = buildWindowRows(allWindows, true),
    },
    apps = {
      kind = "list",
      title = "Pinned Apps",
      hint = appKeys,
      selected = 0,
      rows = pinnedApps,
    },
    eye_breaks = eyeBreakPane(eye),
    shortcuts = {
      kind = "shortcuts",
      title = "Hammerspoon Shortcuts",
      hint = shortcutKeys,
      groups = shortcutGroups,
    },
  }

  local activePane = targetBundle and APP_DEFAULTS[targetBundle] or nil
  if activePane == "app_windows" and #appWindows == 0 then
    activePane = nil
  end
  if not activePane then
    if #appWindows >= 2 then
      activePane = "app_windows"
    elseif #allWindows >= 1 then
      activePane = "all_windows"
    else
      activePane = "apps"
    end
  end

  return {
    rail = rail,
    panes = panes,
    activePane = activePane,
    light = hs.host.interfaceStyle() ~= "Dark",
  }
end

local view

local function openAt(point, targetApp)
  local app = targetApp or hs.application.frontmostApplication()
  local payload = buildPayload(app)

  local bounds = (panel.screenAt(point) or hs.screen.primaryScreen()):frame()
  local sel = payload.panes[payload.activePane].selected or 0
  local rowMidInPane = SIZES["pane-border"] + SIZES.header + SIZES["body-pad"] + (sel + 0.5) * SIZES.row
  local railTop = math.max(0, math.floor(rowMidInPane - FIRST_TILE_MID))
  local anchorX = SIZES["shell-pad"] + SIZES["rail-w"] + SIZES.gap + POINTER_INSET
  local anchorY = SIZES["shell-pad"] + rowMidInPane
  payload.sizes = { ["rail-top"] = railTop }
  for name, px in pairs(SIZES) do
    payload.sizes[name] = px
  end

  local w = math.min(PANEL_W, bounds.w - 2 * SCREEN_MARGIN)
  local h = math.min(math.max(SIZES["pane-h"], railTop + RAIL_H) + 2 * SIZES["shell-pad"], bounds.h - 2 * SCREEN_MARGIN)
  local frame = {
    x = clamp(math.floor(point.x - anchorX), bounds.x + SCREEN_MARGIN, bounds.x + bounds.w - w - SCREEN_MARGIN),
    y = clamp(math.floor(point.y - anchorY), bounds.y + SCREEN_MARGIN, bounds.y + bounds.h - h - SCREEN_MARGIN),
    w = w,
    h = h,
  }

  view:show(payload, function(result)
    if type(result) ~= "table" or result.rail ~= #payload.rail or result.pane ~= payload.activePane then
      fail("unexpected render result: " .. hs.inspect(result))
    end
    return frame, string.format("pane=%s, target=%s", payload.activePane, app and tostring(app:bundleID()) or "none")
  end)
end

-- Rail tiles that run something: { fn, giveBack }.
local RAIL_ACTIONS = {
  mic_mute = { micMute.toggle, true },
  clear_notifications = { clearNotif.clearAll, true },
  -- Not given back: the break screen comes up over it.
  eye_break_due = { eyeBreaks.dueBreakNow, false },
}

-- Panes whose rows bring something forward, by the row's id.
local PANE_FOCUS = {
  app_windows = altTab.focus,
  all_windows = altTab.focus,
  apps = appHotkeys.focus,
}

local function runAction(id)
  local action = RAIL_ACTIONS[id]
  if not action then
    fail("unknown rail action: " .. tostring(id))
  end
  view:close("action " .. id, action[2])
  guarded(action[1])
end

local function pickRow(pane, id)
  if PANE_FOCUS[pane] then
    view:pick("picked " .. pane .. ":" .. tostring(id), PANE_FOCUS[pane], id)
    return
  end
  if pane ~= "eye_breaks" then
    fail("unknown pane pick: " .. tostring(pane) .. ":" .. tostring(id))
  end
  local fn = id == "due" and eyeBreaks.dueBreakNow or nil
  for _, a in ipairs(eyeBreaks.status().actions) do
    if a.id == id then
      fn = a.fn
    end
  end
  if not fn then
    fail("unknown eye_breaks choice: " .. tostring(id))
  end
  view:close("picked eye_breaks:" .. id, EYE_GIVE_BACK[id] == true)
  guarded(fn)
end

local function onDown(event)
  state.mouseMode = nil
  state.targetApp = nil

  local flags = event:getFlags()
  if view.open then
    if next(flags) == nil then
      state.mouseMode = "close_on_up"
      return true
    end
    return false
  end

  if flags:containExactly({ "alt" }) then
    event:setFlags({})
    state.mouseMode = "strip_alt"
    return false
  end
  if next(flags) ~= nil then
    return false
  end

  local pos = event:location()
  local app, axErr = appAtPoint(pos)
  if axErr then
    log("AX lookup failed at (%.0f, %.0f): %s; passing click through", pos.x, pos.y, axErr)
    return false
  end
  state.targetApp = app or hs.application.frontmostApplication()
  state.mouseMode = "open_on_up"
  return true
end

local function onDrag(event)
  if state.mouseMode == "strip_alt" then
    event:setFlags({})
    return false
  end
  return true
end

local function onUp(event)
  local mode = state.mouseMode
  state.mouseMode = nil
  if mode == "strip_alt" then
    event:setFlags({})
    return false
  end
  if mode == "close_on_up" then
    view:close("middle-click toggle", true)
  elseif mode == "open_on_up" then
    local target = state.targetApp
    state.targetApp = nil
    local point = event:location()
    state.listTimer = hs.timer.doAfter(0, function()
      guarded(openAt, point, target)
    end)
  end
  return true
end

local HANDLERS = {
  [TYPES.otherMouseDown] = onDown,
  [TYPES.otherMouseDragged] = onDrag,
  [TYPES.otherMouseUp] = onUp,
}

local function onOtherMouse(event)
  if event:getProperty(BUTTON) ~= MIDDLE then
    return false
  end
  local kind = event:getType()
  -- A drag or release with no gesture of ours under way passes through
  -- untouched, without the guarded call.
  if kind ~= TYPES.otherMouseDown and state.mouseMode == nil then
    return false
  end
  local ok, swallow = guarded(HANDLERS[kind], event)
  if not ok then
    state.mouseMode = nil
    state.targetApp = nil
    return false
  end
  return swallow
end

view = panel.new({
  name = "middle_menu",
  log = log,
  fail = fail,
  guarded = guarded,
  handlers = {
    cancel = function()
      view:close("cancelled", true)
    end,
    run = function(body)
      runAction(body.id)
    end,
    pick = function(body)
      pickRow(body.pane, body.id)
    end,
  },
  onShutdown = function()
    if state.listTimer then
      state.listTimer:stop()
      state.listTimer = nil
    end
    if M.tap then
      M.tap:stop()
    end
  end,
})

function M.open(point, targetApp)
  openAt(point or hs.mouse.absolutePosition(), targetApp)
end

function M.isOpen()
  return view.open
end

M.tap = hs.eventtap.new({ TYPES.otherMouseDown, TYPES.otherMouseDragged, TYPES.otherMouseUp }, onOtherMouse)
M.tap:start()

shortcuts.register({
  group = "Global",
  keys = "Middle-click",
  desc = "Quick HUD (⌥+Middle-click for native middle-click)",
})

return M
