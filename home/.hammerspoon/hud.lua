-- HUD: top-aligned rail and pane, anchored with the pre-selected row directly
-- under the click point when opened by mouse (so middle-click + left-click with
-- no movement flips windows without warping the cursor), or centered on the
-- focused screen when opened by key (cmd_switcher.lua: Left Command, Cmd+Tab,
-- Cmd+`):
--
--   [ Break in 12m     ]   [ Ghostty Windows        3 windows ]
--   [ Mic: Live        ]   [   current window                 ]
--   [ Ghostty        3 ]   [ > * previous window (click here) ]
--   [ Chrome         5 ]   [   older window                   ]
--   [ All windows   14 ]   [                                  ]
--   [ Clear notif    2 ]   [                                  ]
--   [ Shortcuts        ]   [                                  ]
--
-- Trigger rules (every app, browsers included):
--   Plain middle-click: opens the HUD on mouse-up (or dismisses it if open).
--   Option+middle-click: strips Option and passes a native middle-click
--                        through to the app (open link in tab, close tab,
--                        terminal paste).
--   Other modified middle-clicks: pass through untouched.
--
-- The panel lifecycle is panel.lua's.
local windowdMod = require("windowd")
local chrome = require("chrome")
local clearNotif = require("clear_notifications")
local eyeBreaks = require("eye_breaks")
local ghostty = require("ghostty")
local hudRows = require("hud_rows")
local micMute = require("mic_mute")
local panel = require("panel")
local shortcuts = require("shortcuts_registry")
local uiTheme = require("ui_theme")

local M = {}

local TYPES = hs.eventtap.event.types
local BUTTON = hs.eventtap.event.properties.mouseEventButtonNumber
local MIDDLE = 2

-- Pixels, from ui_theme.lua, for both the page's CSS (render() sets them) and
-- placement here.
local SIZES = uiTheme.hud.sizes
local PANE_W = uiTheme.hud.paneW
-- Pixels from the pane's left edge to the pointer: inside the pre-selected row
-- so middle-click + left-click (no mouse movement) flips windows.
local POINTER_INSET = 40
local SHELL_INSET = SIZES["shell-border"] + SIZES["shell-pad"]
local PANEL_W = 2 * SHELL_INSET + SIZES["rail-w"] + SIZES.gap + PANE_W
local PANEL_H = SIZES["pane-h"] + 2 * SHELL_INSET
local SCREEN_MARGIN = 8
local AX_SECONDS = 0.2
local ICON_PX = SIZES.icon

local iconCache = {}
local pageHolds = {}

local function appIcon(appearance, bundleId)
  if not bundleId or bundleId == "" then
    return nil
  end
  local key = appearance .. ":" .. bundleId
  local cached = iconCache[key]
  if cached ~= nil then
    return cached or nil
  end
  local img = hs.image.imageFromAppBundle(bundleId)
  local url = img and img:setSize({ w = ICON_PX, h = ICON_PX }):encodeAsURLString(false, "PNG") or nil
  iconCache[key] = url or false
  return url
end

local log
log, M.logDir = require("event_log").new("hud", { console = false })
local fail, guarded = require("failure").new("hud", log)
local windowd = windowdMod.new(fail, log)

local function markSent(icons)
  for key in pairs(icons) do
    pageHolds[key] = true
  end
end

local view
local tinted = require("hud_tinted_icons").new(ICON_PX, fail, guarded, log, function(urls)
  if not view.open then
    return
  end
  local icons = {}
  for bundle, url in pairs(urls) do
    icons["tinted:" .. bundle] = url
  end
  view:call("setIcons", icons)
  markSent(icons)
end)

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

local function eyeBreakTile(st)
  local tile = { id = "eye_breaks", pane = "eye_breaks", key = "b" }
  if st.stopped then
    tile.title, tile.sub, tile.dot = "Eye breaks stopped", "Reload Hammerspoon", "red"
  elseif st.due then
    local tone = st.due == "long" and "purple" or "red"
    tile.title = st.due == "long" and "Long break due" or "Eye break due"
    tile.dot, tile.badge, tile.badgeTone = tone, st.title, tone
  elseif st.snoozed then
    tile.title, tile.dot = "Break snoozed", "amber"
    tile.badge, tile.badgeTone = st.snoozed, "amber"
  else
    tile.title, tile.dot, tile.badge = "Eye breaks", "off", st.title
  end
  if not st.stopped then
    tile.sub = "Start now"
    tile.quick = { key = "e", action = "eye_break_due" }
  end
  return tile
end

local function eyeBreakPane(st)
  local rows = {}
  local details = {
    short = st.shortLength .. " · " .. st.shortWhen,
    long = st.longLength .. " · " .. st.longWhen,
  }
  if st.due then
    table.insert(rows, {
      id = "due",
      title = "Start due " .. st.due .. " break",
      detail = details[st.due],
      badge = shortcuts.keysFor("eye_break_due"),
    })
  end
  local titles = { short = "Take a short break now", long = "Take a long break now" }
  for _, a in ipairs(st.actions) do
    table.insert(rows, {
      id = a.id,
      title = titles[a.id] or a.title,
      detail = details[a.id],
      disabled = a.disabled,
    })
  end
  return {
    kind = "list",
    title = "Eye Breaks",
    hint = st.title,
    footer = st.lastIdleLine,
    selected = 0,
    rows = rows,
  }
end

local function notificationCount()
  local ok, banners = pcall(clearNotif.bannersIfRunning)
  if not ok then
    log("clear_notifications.bannersIfRunning failed: %s", tostring(banners))
    return nil
  end
  return banners and #banners or 0
end

-- The row (0-based) a list of windows opens on: the one before the current
-- window, which a pick most often wants; the first where there is no other,
-- or no current window to be before.
local function previousRow(windows)
  return windowdMod.leadsWithCurrent(windows) and #windows >= 2 and 1 or 0
end

local function countBadge(n)
  return n > 0 and n or nil
end

-- `count` is nil where the banners could not be read.
local function notificationTile(count)
  local tile = {
    id = "clear_notifications",
    actionId = "clear_notifications",
    key = "n",
    title = "Clear notifications",
    sub = "Dismiss banners",
  }
  if count == nil then
    tile.badge = "?"
  elseif count == 0 then
    tile.sub = "None on screen"
  else
    tile.dot, tile.badge, tile.badgeTone = "amber", count, "amber"
  end
  return tile
end

-- Apps whose windows have a Tile and Pane of their own whatever app is in
-- front. Any other app in front gets "app_windows", keyed w.
local PINNED = {
  { pane = "ghostty_windows", bundle = ghostty.BUNDLE_ID, key = "g", name = "Ghostty" },
  { pane = "chrome_windows", bundle = chrome.BUNDLE_ID, key = "c", name = "Chrome" },
}

-- Panes whose rows bring a window forward, by the row's id.
local WINDOW_PANES = { app_windows = true, all_windows = true }
for _, p in ipairs(PINNED) do
  WINDOW_PANES[p.pane] = true
end

local function windowPane(name, windows, appearance)
  return {
    kind = "list",
    title = name .. " Windows",
    hint = tostring(#windows) .. (#windows == 1 and " window" or " windows"),
    empty = "No " .. name .. " windows",
    selected = previousRow(windows),
    rows = hudRows.build(windows, appearance),
  }
end

-- What the page renders for `targetApp`, given windowd.allWindows(), and the
-- pane of the target app's windows. An unpinned target app gets its own pane
-- when it has two or more windows, or always under `forceFrontPane`.
local function buildPayload(targetApp, allWindows, forceFrontPane)
  local targetBundle = targetApp and targetApp:bundleID() or nil
  local targetName = targetApp and targetApp:name() or "Current app"

  local frontPane = "app_windows"
  local windowLists = {}
  for _, p in ipairs(PINNED) do
    local windows = windowdMod.ofApp(allWindows, p.bundle)
    table.insert(windowLists, { pane = p.pane, key = p.key, name = p.name, sub = "Windows", windows = windows })
    if p.bundle == targetBundle then
      frontPane = p.pane
    end
  end
  if frontPane == "app_windows" then
    local windows = targetBundle and windowdMod.ofApp(allWindows, targetBundle) or {}
    if #windows >= 2 or forceFrontPane then
      table.insert(
        windowLists,
        { pane = frontPane, key = "w", name = targetName, sub = "App windows", windows = windows }
      )
    end
  end

  local mic = micMute.status()
  local eye = eyeBreaks.status()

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
      key = "m",
      title = mic.muted and "Mic: Muted" or "Mic: Live",
      sub = mic.device,
      dot = mic.muted and "off" or "red",
      badge = mic.muted and "MUTE" or "LIVE",
      badgeTone = not mic.muted and "red" or nil,
    },
  }
  for _, l in ipairs(windowLists) do
    table.insert(
      rail,
      { id = l.pane, pane = l.pane, key = l.key, title = l.name, sub = l.sub, badge = countBadge(#l.windows) }
    )
  end
  table.insert(rail, {
    id = "all_windows",
    pane = "all_windows",
    key = "a",
    title = "All windows",
    sub = "Recent",
    badge = countBadge(#allWindows),
  })
  table.insert(rail, notificationTile(notificationCount()))
  table.insert(rail, {
    id = "shortcuts",
    pane = "shortcuts",
    key = "/",
    title = "Shortcuts",
    sub = tostring(shortcutTotal) .. " active",
  })

  local appearance = uiTheme.appearance()

  local panes = {
    all_windows = {
      kind = "list",
      title = "All Windows",
      hint = tostring(#allWindows) .. " recent" .. (allWindows.searching and ", still searching" or ""),
      empty = "No windows listed by windowd",
      selected = previousRow(allWindows),
      rows = hudRows.build(allWindows, appearance),
    },
    eye_breaks = eyeBreakPane(eye),
    shortcuts = {
      kind = "shortcuts",
      title = "Hammerspoon Shortcuts",
      hint = tostring(shortcutTotal) .. " active",
      groups = shortcutGroups,
    },
  }
  local activePane = "all_windows"
  for _, l in ipairs(windowLists) do
    panes[l.pane] = windowPane(l.name, l.windows, appearance)
    if l.pane == frontPane and #l.windows >= 2 then
      activePane = frontPane
    end
  end

  local newIcons = {}
  local function offer(key, url)
    if url and not pageHolds[key] then
      newIcons[key] = url
    end
  end
  for _, w in ipairs(allWindows) do
    local bundle = w.appBundleId
    if bundle and bundle ~= "" then
      offer(appearance .. ":" .. bundle, appIcon(appearance, bundle))
      offer("tinted:" .. bundle, tinted.icon(bundle))
    end
  end

  return {
    rail = rail,
    panes = panes,
    activePane = activePane,
    icons = next(newIcons) and newIcons or nil,
    colors = uiTheme.palette(uiTheme.themeFor(targetBundle), appearance),
  },
    frontPane
end

local closed = function() end
-- How many times the HUD has been shown, for openAt to tell one shown while
-- it waited.
local shows = 0

-- Shows `payload`, built for `app`, with its pre-selected row under `point`;
-- with no point (opened by key), centered on the focused screen.
local function showPayload(payload, app, point)
  shows = shows + 1
  local screen = point and (panel.screenAt(point) or hs.screen.primaryScreen()) or panel.focusedScreen()
  -- fullFrame rather than frame: the HUD floats above the Dock (popUpMenu
  -- level) and frame() reserves the Dock strip even in full-screen Spaces.
  local bounds = screen:fullFrame()
  payload.sizes = SIZES

  local w = math.min(PANEL_W, bounds.w - 2 * SCREEN_MARGIN)
  local h = math.min(PANEL_H, bounds.h - 2 * SCREEN_MARGIN)
  local frame = panel.centered(bounds, w, h)
  if point then
    local sel = payload.panes[payload.activePane].selected or 0
    local rowMidInPane = SIZES["pane-border"] + SIZES.header + SIZES["body-pad"] + (sel + 0.5) * SIZES.row
    local anchorX = SHELL_INSET + SIZES["rail-w"] + SIZES.gap + POINTER_INSET
    local anchorY = SHELL_INSET + rowMidInPane
    frame.x = clamp(math.floor(point.x - anchorX), bounds.x + SCREEN_MARGIN, bounds.x + bounds.w - w - SCREEN_MARGIN)
    frame.y = clamp(math.floor(point.y - anchorY), bounds.y + SCREEN_MARGIN, bounds.y + bounds.h - h - SCREEN_MARGIN)
  end

  view:show(payload, frame, function(result)
    if type(result) ~= "table" or result.rail ~= #payload.rail or result.pane ~= payload.activePane then
      fail("unexpected render result: " .. hs.inspect(result))
    end
    if payload.icons then
      markSent(payload.icons)
    end
    return string.format("pane=%s, target=%s", payload.activePane, app and tostring(app:bundleID()) or "none")
  end)
  tinted.flush()
end

local function openAt(point, targetApp)
  local app = targetApp or view:appInFront()
  local showsBefore, openBefore = shows, view.open
  local allWindows = windowd.allWindows()
  -- A key or a click may have shown the HUD or closed it while windowd was
  -- asked: what that did stands.
  if shows ~= showsBefore or view.open ~= openBefore then
    log("open: dropped, the HUD was %s while windowd was asked", view.open and "shown" or "closed")
    return
  end
  showPayload(buildPayload(app, allWindows), app, point)
end

-- Rail tiles that run something. Not picks, a break included: its screen
-- takes no keyboard.
local RAIL_ACTIONS = {
  mic_mute = micMute.toggle,
  clear_notifications = clearNotif.clearAll,
  eye_break_due = eyeBreaks.dueBreakNow,
}

local function runAction(id)
  local action = RAIL_ACTIONS[id]
  if not action then
    fail("unknown rail action: " .. tostring(id))
  end
  view:close("action " .. id)
  guarded(action)
end

local function pickRow(pane, id)
  if WINDOW_PANES[pane] then
    view:pick("picked " .. pane .. ":" .. tostring(id), windowd.focus, id)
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
  view:close("picked eye_breaks:" .. id)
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
    view:close("middle-click toggle")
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
  name = "hud",
  log = log,
  fail = fail,
  guarded = guarded,
  handlers = {
    cancel = function()
      view:close("cancelled")
    end,
    run = function(body)
      runAction(body.id)
    end,
    pick = function(body)
      pickRow(body.pane, body.id)
    end,
    -- The page's answer to commitSwitch(): a window comes forward; a row of
    -- any other pane (an eye-break choice) is not run by letting go of a key.
    commit = function(body)
      if WINDOW_PANES[body.pane] and body.id then
        view:pick("cmd-switch " .. tostring(body.id), windowd.focus, body.id)
      else
        view:close(string.format("cmd-switch empty (pane=%s, id=%s)", tostring(body.pane), tostring(body.id)))
      end
    end,
  },
  onClose = function()
    closed()
  end,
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

-- The rest is for cmd_switcher.lua, the HUD by keyboard.

-- Opens centered, or closes when open.
function M.toggle(why)
  if view.open then
    view:close(why)
  else
    openAt(nil)
  end
end

function M.close(why)
  view:close(why)
end

-- Closes for the window `id`, which comes forward: a switch let go of before
-- the page had it. Returns whether it came forward.
function M.pickWindow(id)
  return view:pick("cmd-switch " .. tostring(id), windowd.focus, id)
end

-- The app a switch starts from: the one the HUD is up over, when it is up.
function M.appInFront()
  return view:appInFront()
end

-- `fn` is called whenever the HUD closes, whatever closed it.
function M.onClose(fn)
  closed = fn
end

-- Opens centered for a hold-to-switch: on the pane of `scope`'s windows ("all",
-- or "app" for `app`'s, pinned or not), its row `index` (1-based) selected,
-- `held` the keys held; `allWindows` is windowd.allWindows(), which the caller
-- has. From here the page owns the selection: stepSwitch moves it and
-- commitSwitch brings it forward (handlers.commit).
function M.openSwitch(app, allWindows, scope, index, held)
  if scope ~= "all" and scope ~= "app" then
    fail("openSwitch: unknown scope " .. tostring(scope))
  end
  local payload, frontPane = buildPayload(app, allWindows, scope == "app")
  local pane = scope == "app" and frontPane or "all_windows"
  payload.activePane = pane
  payload.panes[pane].selected = math.max(0, index - 1)
  payload.switchMode = held
  showPayload(payload, app)
end

function M.stepSwitch(delta)
  view:call("moveSelection", delta)
end

function M.commitSwitch()
  view:call("commit")
end

-- The switch is over on the page, which turns to Search on its pane.
function M.startSearch()
  view:call("startSearch")
end

M.tap = hs.eventtap.new({ TYPES.otherMouseDown, TYPES.otherMouseDragged, TYPES.otherMouseUp }, onOtherMouse)
M.tap:start()

shortcuts.register({
  group = "Global",
  keys = "Middle-click",
  desc = "HUD (⌥+Middle-click for native middle-click)",
})
shortcuts.register({
  group = "HUD",
  keys = "S",
  desc = "Search active pane (also during Switch)",
})

return M
