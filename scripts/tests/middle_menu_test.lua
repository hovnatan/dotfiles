-- middle_menu.lua (through real alttab.lua and shortcuts_registry.lua) against
-- Hammerspoon doubles:
--
--   plain middle-click (any app)  --> swallow down/drag/up, open HUD on up
--   Option+middle-click (any app) --> strip alt flag, pass native middle-click
--   other modified middle-clicks  --> pass through untouched
--   rail actions / pane picks     --> dispatch cleanly, focus restore, error guard
--
-- Runs under plain Lua in CI on Linux and macOS.
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local world

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

local TYPES = {
  otherMouseDown = "otherMouseDown",
  otherMouseDragged = "otherMouseDragged",
  otherMouseUp = "otherMouseUp",
}
local PROPS = {
  mouseEventButtonNumber = "button",
  eventSourceUserData = "userData",
  mouseEventClickState = "clickState",
}

local function makeFlags(list)
  local set = {}
  for _, k in ipairs(list or {}) do
    set[k] = true
  end
  return setmetatable(set, {
    __index = {
      containExactly = function(self, wanted)
        local n = 0
        for _ in pairs(self) do
          n = n + 1
        end
        if n ~= #wanted then
          return false
        end
        for _, k in ipairs(wanted) do
          if not self[k] then
            return false
          end
        end
        return true
      end,
    },
  })
end

local function makeMouseEvent(kind, pos, opts)
  opts = opts or {}
  local props = {
    button = opts.button == nil and 2 or opts.button,
    userData = opts.userData or 0,
    clickState = opts.clickState or 1,
  }
  local flags = makeFlags(opts.flags)
  return {
    getType = function()
      return kind
    end,
    location = function()
      return pos
    end,
    getFlags = function()
      return flags
    end,
    setFlags = function(_, nextFlags)
      flags = makeFlags(nextFlags)
    end,
    getProperty = function(_, prop)
      return props[prop]
    end,
    setProperty = function(_, prop, val)
      props[prop] = val
    end,
    post = function()
      table.insert(world.posted, {
        kind = kind,
        pos = pos,
        button = props.button,
        userData = props.userData,
        clickState = props.clickState,
      })
    end,
  }
end

local function makeApp(pid, bundle, name)
  return {
    pid = function()
      return pid
    end,
    bundleID = function()
      return bundle
    end,
    name = function()
      return name
    end,
    activate = function()
      table.insert(world.activated, bundle)
    end,
  }
end

local function viewDouble()
  local view = {}
  for _, name in ipairs({
    "windowStyle",
    "allowTextEntry",
    "transparent",
    "shadow",
    "level",
    "behavior",
    "html",
  }) do
    view[name] = function(self)
      return self
    end
  end
  function view.frame(self, value)
    world.frame = value
    return self
  end
  function view.navigationCallback(self, fn)
    world.navigate = fn
    return self
  end
  function view.windowCallback(self, fn)
    world.onWindow = fn
    return self
  end
  function view.alpha(self, value)
    table.insert(world.calls, "alpha " .. value)
    world.alpha = value
    return self
  end
  function view.show(self)
    table.insert(world.calls, "show")
    return self
  end
  function view.hide(self)
    table.insert(world.calls, "hide")
    return self
  end
  function view.delete(self)
    world.deleted = (world.deleted or 0) + 1
    return self
  end
  function view.evaluateJavaScript(_, code, callback)
    table.insert(world.calls, code:match("^%w+"))
    if callback then
      local payload = world.lastPayload
      callback({ rail = payload and #payload.rail or 0, pane = payload and payload.activePane or nil }, nil)
    end
  end
  return view
end

local function stubHs()
  local screen = {
    fullFrame = function()
      return { x = 0, y = 0, w = 1920, h = 1080 }
    end,
    frame = function()
      return { x = 0, y = 0, w = 1920, h = 1080 }
    end,
  }
  return {
    configdir = repo .. "/home/.hammerspoon",
    processInfo = { bundleID = "org.hammerspoon.Hammerspoon" },
    inspect = tostring,
    alert = {
      show = function(msg)
        table.insert(world.alerts, msg)
        note("alert: %s", msg)
      end,
    },
    eventtap = {
      event = {
        types = TYPES,
        properties = PROPS,
        newMouseEvent = function(kind, pos)
          return makeMouseEvent(kind, pos)
        end,
      },
      new = function(_, fn)
        world.onMouse = fn
        return {
          start = function()
            world.tapRunning = true
          end,
          stop = function()
            world.tapRunning = false
          end,
        }
      end,
    },
    axuielement = {
      systemWideElement = function()
        return {
          setTimeout = function(_, secs)
            world.axTimeout = secs
          end,
          elementAtPosition = function()
            if world.axError then
              return nil, world.axError
            end
            if world.underPid == nil then
              return nil, nil
            end
            return {
              pid = function()
                return world.underPid
              end,
            }
          end,
        }
      end,
    },
    hotkey = {
      getHotkeys = function()
        return {}
      end,
    },
    application = {
      applicationForPID = function(pid)
        return world.appsByPid[pid]
      end,
      frontmostApplication = function()
        return world.frontApp
      end,
    },
    execute = function(cmd)
      table.insert(world.execs, cmd)
      if cmd:find("--detailed-list", 1, true) then
        return "WINDOWS_JSON", true, "exit", 0
      end
      if cmd:find("--focus=", 1, true) then
        if world.focusFail then
          return "Couldn't execute command", false, "exit", 1
        end
        return "", true, "exit", 0
      end
      error("unexpected hs.execute: " .. cmd)
    end,
    json = {
      decode = function()
        return { windows = world.windows }
      end,
      encode = function(data)
        world.lastPayload = data
        return "{}"
      end,
    },
    webview = {
      usercontent = {
        new = function()
          return {
            setCallback = function(_, fn)
              world.onMessage = fn
            end,
          }
        end,
      },
      new = function()
        return viewDouble()
      end,
    },
    drawing = {
      windowLevels = { popUpMenu = 101 },
      windowBehaviors = { moveToActiveSpace = 2, fullScreenAuxiliary = 256 },
    },
    geometry = {
      point = function(x, y)
        return {
          x = x,
          y = y,
          inside = function()
            return true
          end,
        }
      end,
    },
    screen = {
      allScreens = function()
        return { screen }
      end,
      primaryScreen = function()
        return screen
      end,
    },
    mouse = {
      absolutePosition = function()
        return { x = 800, y = 400 }
      end,
    },
    host = {
      interfaceStyle = function()
        return "Dark"
      end,
    },
    focus = function()
      table.insert(world.calls, "focus")
    end,
    timer = {
      doAfter = function(seconds, fn)
        local t = { seconds = seconds, fire = fn, stopped = false }
        function t:stop()
          self.stopped = true
        end
        if seconds == 0 then
          world.listTimer = t
        elseif seconds == 1 then
          world.revealTimer = t
        else
          world.holdTimer = t
        end
        return t
      end,
    },
  }
end

local GHOSTTY_APP = makeApp(10, "com.mitchellh.ghostty", "Ghostty")
local CHROME_APP = makeApp(20, "com.google.Chrome", "Google Chrome")
local SLACK_APP = makeApp(30, "com.tinyspeck.slackmacgap", "Slack")

local DEFAULT_WINDOWS = {
  { id = 101, title = "[vm/api]", appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = 0 },
  { id = 102, title = "~/.dotfiles", appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = 2 },
  { id = 201, title = "Docs", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 1 },
  { id = 301, title = "Slack", appBundleId = "com.tinyspeck.slackmacgap", appName = "Slack", lastFocusOrder = 3 },
}

local function loadMod(opts)
  opts = opts or {}
  world = {
    calls = {},
    alerts = {},
    activated = {},
    posted = {},
    execs = {},
    actions = {},
    windows = opts.windows or DEFAULT_WINDOWS,
    appsByPid = { [10] = GHOSTTY_APP, [20] = CHROME_APP, [30] = SLACK_APP },
    frontApp = opts.frontApp or GHOSTTY_APP,
    underPid = opts.underPid == nil and 10 or opts.underPid,
    axError = opts.axError,
    focusFail = opts.focusFail or false,
    micMuted = opts.micMuted or false,
    eyeStatus = opts.eyeStatus or {
      title = "12m",
      due = false,
      snoozed = nil,
      shortWhen = "due in 12m",
      longWhen = "due in 50m",
      stopped = false,
    },
    banners = opts.banners or { { desc = "a" }, { desc = "b" } },
  }

  for _, name in ipairs({
    "middle_menu",
    "panel",
    "alttab",
    "shortcuts_registry",
    "event_log",
    "failure",
    "mic_mute",
    "eye_breaks",
    "clear_notifications",
    "app_hotkeys",
  }) do
    package.loaded[name] = nil
  end

  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          note("module: %s", string.format(fmt, ...))
        end, "/logs/middle_menu"
      end,
    }
  end
  package.loaded.mic_mute = {
    status = function()
      return { muted = world.micMuted, talking = false, device = "MacBook Mic" }
    end,
    toggle = function()
      table.insert(world.actions, "mic_toggle")
    end,
  }
  package.loaded.eye_breaks = {
    status = function()
      local eb = package.loaded.eye_breaks
      world.eyeStatus.actions = {
        { id = "short", title = "Take a 30s break now", fn = eb.breakNow },
        { id = "long", title = "Take a 10m break now", fn = eb.longBreakNow },
        { id = "snooze", title = "Snooze this break for 10m", fn = eb.snooze, disabled = not world.eyeStatus.due },
        {
          id = "long_snooze",
          title = "Snooze this break for 30m",
          fn = eb.longSnooze,
          disabled = not world.eyeStatus.due,
        },
        { id = "cancel", title = "Cancel this break", fn = eb.cancel, disabled = not world.eyeStatus.due },
      }
      return world.eyeStatus
    end,
    dueBreakNow = function()
      table.insert(world.actions, "eye_due")
    end,
    breakNow = function()
      table.insert(world.actions, "eye_short")
    end,
    longBreakNow = function()
      table.insert(world.actions, "eye_long")
    end,
    snooze = function()
      table.insert(world.actions, "eye_snooze")
    end,
    longSnooze = function()
      table.insert(world.actions, "eye_long_snooze")
    end,
    cancel = function()
      table.insert(world.actions, "eye_cancel")
    end,
  }
  package.loaded.clear_notifications = {
    bannersIfRunning = function()
      return #world.banners > 0 and world.banners or nil
    end,
    clearAll = function()
      table.insert(world.actions, "clear_notif")
    end,
  }
  package.loaded.app_hotkeys = {
    list = function()
      return {
        { id = "chrome_personal", title = "Chrome (personal)", shortcut = "⌥1" },
        { id = "ghostty", title = "Ghostty", shortcut = "⌥5" },
      }
    end,
    focus = function(id)
      table.insert(world.actions, "app:" .. id)
    end,
  }

  _G.hs = stubHs()
  if opts.prevShutdown then
    _G.hs.shutdownCallback = opts.prevShutdown
  end
  -- The badges the HUD looks up, registered by eye_breaks.lua and shortcuts.lua.
  local registry = require("shortcuts_registry")
  registry.register({ id = "eye_break_due", group = "Global", keys = "⌥9", desc = "Start due eye break" })
  registry.register({ id = "shortcuts", group = "Global", keys = "⌥/", desc = "Show shortcuts" })
  local mod = require("middle_menu")
  world.navigate("didFinishNavigation")
  return mod
end

local function say(body)
  world.onMessage({ body = body })
end

local failures = 0
local function test(name, fn)
  scenario = name
  local ok, err = pcall(fn)
  if ok then
    note("PASS")
  else
    failures = failures + 1
    note("FAIL: %s", tostring(err))
  end
end

test("plain middle-click on Ghostty swallows down/drag/up and opens app_windows anchored at gap", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  assert(world.tapRunning, "tap started")
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 800, y = 400 })), true, "down swallowed")
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseDragged, { x = 804, y = 402 })), true, "drag swallowed")
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 804, y = 402 })), true, "up swallowed")
  assert(world.listTimer, "deferred open scheduled")

  world.listTimer.fire()
  assert(mod.isOpen(), "HUD open")
  eq(world.alpha, 0, "transparent until painted")
  eq(world.lastPayload.activePane, "app_windows", "default pane for Ghostty")
  eq(world.lastPayload.panes.app_windows.selected, 1, "2nd window pre-selected (0-based)")
  eq(#world.lastPayload.panes.app_windows.rows, 2, "only Ghostty windows")
  -- Pointer lands 40 px inside the right pane (2 + 216 + 14 + 40 = 272) and
  -- vertically centered on row 2 (2 + 1 + 36 + 6 + 1.5*44 = 111), with the
  -- left rail staggered down so its top tile (Mic) sits level with row 2.
  eq(world.frame.x, 804 - 272, "anchored 40px inside right pane")
  eq(world.frame.y, 402 - 111, "anchored vertically on row 2 middle")
  eq(world.lastPayload.sizes["rail-top"], 84, "left rail staggered down to align Mic tile with row 2")

  say({ action = "painted", opening = 1 })
  eq(world.alpha, 1, "revealed on painted")
end)

test("single-window app falls back to all_windows pane with row 2 selected", function()
  local mod = loadMod({ frontApp = SLACK_APP, underPid = 30 })
  mod.open({ x = 800, y = 400 }, SLACK_APP)
  eq(world.lastPayload.activePane, "all_windows", "single-window app falls back to all_windows")
  eq(world.lastPayload.panes.all_windows.selected, 1, "2nd overall window selected")
  eq(#world.lastPayload.panes.app_windows.rows, 1, "app_windows still holds Slack's 1 window")
end)

test("plain middle-click in Chrome opens HUD immediately on release", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 600, y = 300 })), true, "down swallowed in Chrome")
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 600, y = 300 })), true, "up swallowed in Chrome")
  world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened in Chrome")
end)

test("Option+middle-click strips alt and passes native middle-click through", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  local down = makeMouseEvent(TYPES.otherMouseDown, { x = 600, y = 300 }, { flags = { "alt" } })
  local drag = makeMouseEvent(TYPES.otherMouseDragged, { x = 610, y = 300 }, { flags = { "alt" } })
  local up = makeMouseEvent(TYPES.otherMouseUp, { x = 610, y = 300 }, { flags = { "alt" } })

  eq(world.onMouse(down), false, "down passes through")
  eq(next(down:getFlags()), nil, "alt stripped on down")
  eq(world.onMouse(drag), false, "drag passes through")
  eq(next(drag:getFlags()), nil, "alt stripped on drag")
  eq(world.onMouse(up), false, "up passes through")
  eq(next(up:getFlags()), nil, "alt stripped on up")
  assert(not mod.isOpen(), "HUD did not open")
end)

test("Cmd+middle-click passes through untouched with flags preserved", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  local down = makeMouseEvent(TYPES.otherMouseDown, { x = 500, y = 500 }, { flags = { "cmd" } })
  eq(world.onMouse(down), false, "Cmd+middle passes through")
  assert(down:getFlags().cmd, "cmd flag preserved")
  assert(not mod.isOpen(), "HUD did not open")
end)

test("rail actions close immediately, restore focus, and run target module", function()
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    micMuted = true,
    eyeStatus = {
      title = "(+5m)",
      due = "short",
      snoozed = nil,
      shortWhen = "5m overdue",
      longWhen = "due in 30m",
      stopped = false,
    },
  })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(world.lastPayload.rail[1].actionId, "eye_break_due", "overdue break tile is first and clickable")
  eq(world.lastPayload.rail[2].label, "Mic: Muted", "live mic muted label is second")
  eq(world.lastPayload.rail[2].dot, "off", "muted mic uses neutral dot, not red")
  eq(world.lastPayload.rail[2].tone, nil, "muted mic has no red border")
  eq(world.lastPayload.rail[6].badge, 2, "live notification count")

  say({ action = "run", id = "mic_mute" })
  assert(not mod.isOpen(), "closed immediately after mic toggle")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(world.actions[1], "mic_toggle", "mic_mute.toggle called")

  world.activated = {}
  world.actions = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "run", id = "clear_notifications" })
  assert(not mod.isOpen(), "closed after clear_notifications")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(world.actions[1], "clear_notif", "clear_notifications.clearAll called")

  world.activated = {}
  world.actions = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "run", id = "eye_break_due" })
  assert(not mod.isOpen(), "closed after eye_break_due")
  eq(#world.activated, 0, "does not reactivate previous app over break overlay")
  eq(world.actions[1], "eye_due", "eye_breaks.dueBreakNow called")
end)

test("picking window focuses via AltTab and restores previous app if focus fails", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "app_windows", id = "102" })
  assert(not mod.isOpen(), "closed after pick")
  eq(#world.activated, 0, "did not reactivate previous on success")
  assert(world.execs[#world.execs]:find("--focus=102", 1, true), "AltTab focus called")

  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, focusFail = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "app_windows", id = "102" })
  eq(world.activated[1], "com.mitchellh.ghostty", "restored previous app on focus failure")
  assert(#world.alerts == 1, "failure alerted")
end)

test("picking app and eye_breaks snooze dispatch through module APIs", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "apps", id = "chrome_personal" })
  eq(world.actions[1], "app:chrome_personal", "app_hotkeys.focus called")

  world.activated = {}
  world.actions = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "eye_breaks", id = "snooze" })
  eq(world.actions[1], "eye_snooze", "eye_breaks.snooze called")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored after snooze")
end)

test("middle-click while open closes HUD and restores focus; focus loss does not reactivate", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  assert(mod.isOpen(), "open")
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 800, y = 400 })), true, "down swallowed while open")
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 800, y = 400 })), true, "up swallowed while open")
  assert(not mod.isOpen(), "closed on middle-click")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")

  world.activated = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  world.onWindow("focusChange", nil, false)
  assert(not mod.isOpen(), "closed on focus loss")
  eq(#world.activated, 0, "no reactivation on focus loss")
end)

test("AX lookup error passes middle-click through safely and shutdown cleans up", function()
  local prevCalled = false
  loadMod({
    axError = "timed out",
    prevShutdown = function()
      prevCalled = true
    end,
  })
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 500, y = 500 })), false, "passes through on AX error")

  _G.hs.shutdownCallback()
  eq(world.tapRunning, false, "tap stopped on shutdown")
  eq(world.deleted, 1, "webview deleted on shutdown")
  assert(prevCalled, "previous shutdownCallback chained")
end)

if failures > 0 then
  note("FAILED: %d scenario(s)", failures)
  os.exit(1)
end
note("ALL PASSED")
