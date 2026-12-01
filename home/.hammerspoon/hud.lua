-- HUD: top-aligned rail and pane, anchored with the pre-selected row directly
-- under the click point when opened by mouse (so middle-click + left-click with
-- no movement flips windows without warping the cursor), or centered on the
-- focused screen when opened by key (cmd_switcher.lua: Left Command, Cmd+Tab,
-- Cmd+`):
--
--   [ Break in 12m     ]   [ Ghostty Windows        3 windows ]
--   [ Mic: Live        ]   [   current window                 ]
--   [ App windows    3 ]   [ > * previous window (click here) ]
--   [ All windows   14 ]   [   older window                   ]
--   [ Apps        ⌥1-4 ]   [                                  ]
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
local alttabMod = require("alttab")
local appHotkeys = require("app_hotkeys")
local chrome = require("chrome")
local clearNotif = require("clear_notifications")
local eyeBreaks = require("eye_breaks")
local localCfg = require("local_config")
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
  ["shell-border"] = 2,
  ["shell-pad"] = 10,
  ["rail-w"] = 216,
  gap = 10,
  ["pane-border"] = 1,
  header = 36,
  ["body-pad"] = 6,
  row = 44,
  ["pane-h"] = 400,
}
local PANE_W = 420
-- Pixels from the pane's left edge to the pointer: inside the pre-selected row
-- so middle-click + left-click (no mouse movement) flips windows.
local POINTER_INSET = 40
local SHELL_INSET = SIZES["shell-border"] + SIZES["shell-pad"]
local PANEL_W = 2 * SHELL_INSET + SIZES["rail-w"] + SIZES.gap + PANE_W
local PANEL_H = SIZES["pane-h"] + 2 * SHELL_INSET
local SCREEN_MARGIN = 8
local AX_SECONDS = 0.2
local ICON_PX = 24

-- Encoded app icon data URLs keyed by "<appearance>:<bundleId>" (false when
-- unavailable), and which ones the loaded page already holds in its own cache.
local iconCache = {}
local sentIcons = {}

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

-- The theme the HUD takes over an app (bundle ID -> theme); neutral over any
-- other.
local APP_THEMES = {
  ["com.mitchellh.ghostty"] = "gruvbox",
}

-- The bundle id scripts/macos/build_zathura_app.sh gives Helpers/Zathura.app.
local ZATHURA_VIEWER = "com.hovnatan.zathura.viewer"

-- Chrome profiles tagged by role; any other shows under its own name.
local CHROME_ROLES = {
  { dir = localCfg.work_chrome_profile, label = "Work", tone = "amber" },
  { dir = localCfg.default_chrome_profile, label = "Personal", tone = "green" },
}

local log
log, M.logDir = require("event_log").new("hud", { console = false })
local fail, guarded = require("failure").new("hud", log)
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

-- The tag { text, tone } for the profile suffix of a Chrome window's title.
local function chromeProfileTag(profile)
  for _, role in ipairs(CHROME_ROLES) do
    local name = chrome.profileName(role.dir)
    if name and chrome.profileMatchesTitle(profile, name) then
      return { text = role.label, tone = role.tone }
    end
  end
  return { text = chrome.profileShortName(profile), tone = "purple" }
end

local function buildWindowRows(windows, iconAppearance)
  local rows = {}
  for i, w in ipairs(windows) do
    local title, tag = w.title, nil
    if w.appBundleId == chrome.BUNDLE_ID then
      local profile
      title, profile = chrome.parseWindowTitle(w.title)
      tag = profile and chromeProfileTag(profile)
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
    local rowTag = tag
    if tag and iconAppearance then
      rowTag = { text = tag.text, tone = tag.tone, trailing = true }
    end
    local icon = nil
    if iconAppearance and w.appBundleId and w.appBundleId ~= "" then
      icon = iconAppearance .. ":" .. w.appBundleId
    end
    table.insert(rows, {
      id = string.format("%d", w.id),
      title = displayTitle,
      detail = detail,
      tag = rowTag,
      icon = icon,
    })
  end
  return rows
end

local function eyeBreakTile(st)
  local tile = { id = "eye_breaks", pane = "eye_breaks", key = "b" }
  if st.stopped then
    tile.label, tile.sub, tile.dot, tile.tone = "Eye breaks stopped", "Reload Hammerspoon", "red", "red"
  elseif st.due then
    local tone = st.due == "long" and "purple" or "red"
    tile.label = st.due == "long" and "Long break due" or "Eye break due"
    tile.dot, tile.tone, tile.badge, tile.badgeTone = tone, tone, st.title, tone
    tile.actionId = "eye_break_due"
  elseif st.snoozed then
    tile.label, tile.dot = "Break snoozed", "amber"
    tile.badge, tile.badgeTone = st.snoozed, "amber"
  else
    tile.label, tile.dot, tile.badge = "Eye breaks", "green", st.title
  end
  if not st.stopped then
    tile.sub = "Start now"
    tile.quick = { key = "e", action = "eye_break_due" }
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

-- What the page renders for `targetApp`, given altTab.allWindows().
local function buildPayload(targetApp, allWindows)
  local targetBundle = targetApp and targetApp:bundleID() or nil
  local targetName = targetApp and targetApp:name() or "Current app"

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
      key = "w",
      label = targetName,
      sub = "App windows",
      badge = #appWindows,
    },
    {
      id = "all_windows",
      pane = "all_windows",
      key = "a",
      label = "All windows",
      sub = "Recent (AltTab)",
      badge = #allWindows,
    },
    {
      id = "apps",
      pane = "apps",
      key = "p",
      label = "Apps",
      sub = "Pinned switcher",
      badge = appKeys,
    },
    {
      id = "clear_notifications",
      actionId = "clear_notifications",
      key = "c",
      label = "Clear notifications",
      sub = notifCount == 0 and "None on screen" or "Dismiss banners",
      dot = (notifCount and notifCount > 0) and "amber" or nil,
      badge = notifCount ~= nil and notifCount or "?",
      badgeTone = (notifCount and notifCount > 0) and "amber" or nil,
    },
    {
      id = "shortcuts",
      pane = "shortcuts",
      key = "/",
      label = "Shortcuts",
      sub = tostring(shortcutTotal) .. " active",
    },
  }

  local dark = hs.host.interfaceStyle() == "Dark"
  local appearance = dark and "dark" or "light"

  local panes = {
    app_windows = {
      kind = "list",
      title = targetName .. " Windows",
      hint = tostring(#appWindows) .. (#appWindows == 1 and " window" or " windows"),
      empty = "No windows for " .. targetName,
      selected = #appWindows >= 2 and 1 or 0,
      rows = buildWindowRows(appWindows, nil),
    },
    all_windows = {
      kind = "list",
      title = "All Windows",
      hint = tostring(#allWindows) .. " recent",
      empty = "No windows listed by AltTab",
      selected = #allWindows >= 2 and 1 or 0,
      rows = buildWindowRows(allWindows, appearance),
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
      hint = tostring(shortcutTotal) .. " active",
      groups = shortcutGroups,
    },
  }

  local activePane
  if #appWindows >= 2 then
    activePane = "app_windows"
  elseif #allWindows >= 1 then
    activePane = "all_windows"
  else
    activePane = "apps"
  end

  local newIcons = {}
  for _, w in ipairs(allWindows) do
    local bundle = w.appBundleId
    if bundle and bundle ~= "" then
      local key = appearance .. ":" .. bundle
      if not sentIcons[key] and not newIcons[key] then
        local url = appIcon(appearance, bundle)
        if url then
          newIcons[key] = url
        end
      end
    end
  end

  return {
    rail = rail,
    panes = panes,
    activePane = activePane,
    icons = next(newIcons) and newIcons or nil,
    light = not dark,
    theme = APP_THEMES[targetBundle] or "neutral",
  }
end

local view
local closed = function() end

-- Shows `payload`, built for `app`, with its pre-selected row under `point`;
-- with no point (opened by key), centered on the focused screen.
local function showPayload(payload, app, point)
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

  view:show(payload, function(result)
    if type(result) ~= "table" or result.rail ~= #payload.rail or result.pane ~= payload.activePane then
      fail("unexpected render result: " .. hs.inspect(result))
    end
    if payload.icons then
      for bundle in pairs(payload.icons) do
        sentIcons[bundle] = true
      end
    end
    return frame, string.format("pane=%s, target=%s", payload.activePane, app and tostring(app:bundleID()) or "none")
  end)
end

local function openAt(point, targetApp)
  local app = targetApp or view:appInFront()
  showPayload(buildPayload(app, altTab.allWindows()), app, point)
end

-- Rail tiles that run something. Not picks, a break included: its screen
-- takes no keyboard.
local RAIL_ACTIONS = {
  mic_mute = micMute.toggle,
  clear_notifications = clearNotif.clearAll,
  eye_break_due = eyeBreaks.dueBreakNow,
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
  view:close("action " .. id)
  guarded(action)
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
    -- The page's answer to commitSwitch(): a window or an app comes forward;
    -- a row of any other pane (an eye-break choice) is not run by letting go
    -- of a key.
    commit = function(body)
      local focus = PANE_FOCUS[body.pane]
      if focus and body.id then
        view:pick("cmd-switch " .. tostring(body.id), focus, body.id)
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
  return view:pick("cmd-switch " .. tostring(id), altTab.focus, id)
end

-- The app a switch starts from: the one the HUD is up over, when it is up.
function M.appInFront()
  return view:appInFront()
end

-- `fn` is called whenever the HUD closes, whatever closed it.
function M.onClose(fn)
  closed = fn
end

-- Opens centered for a hold-to-switch: on `pane`, its row `index` (1-based)
-- selected, `label` the keys held; `allWindows` is altTab.allWindows(), which
-- the caller has. From here the page owns the selection: stepSwitch moves it
-- and commitSwitch brings it forward (handlers.commit).
function M.openSwitch(app, allWindows, pane, index, label)
  local payload = buildPayload(app, allWindows)
  payload.activePane = pane
  payload.panes[pane].selected = math.max(0, index - 1)
  payload.switchMode = label
  showPayload(payload, app)
end

function M.stepSwitch(delta)
  view:call("moveSelection", delta)
end

function M.commitSwitch()
  view:call("commit")
end

M.tap = hs.eventtap.new({ TYPES.otherMouseDown, TYPES.otherMouseDragged, TYPES.otherMouseUp }, onOtherMouse)
M.tap:start()

shortcuts.register({
  group = "Global",
  keys = "Middle-click",
  desc = "HUD (⌥+Middle-click for native middle-click)",
})

return M
