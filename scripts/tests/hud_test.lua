-- hud.lua and cmd_switcher.lua (through real panel.lua, alttab.lua
-- and shortcuts_registry.lua) against Hammerspoon doubles:
--
--   plain middle-click (any app)  --> swallow down/drag/up, open HUD on up
--   Option+middle-click (any app) --> strip alt flag, pass native middle-click
--   other modified middle-clicks  --> pass through untouched
--   rail actions / pane picks     --> dispatch cleanly, focus restore, error guard
--   Left Command tapped alone     --> HUD centered, or closed
--   Cmd+Tab / Cmd+`               --> a flick focuses with no HUD; held, the
--                                     HUD, whose page is told the steps and
--                                     the release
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

-- The HUD's sizes are ui_theme.lua's, which scale with its BASE_FONT: what
-- follows from them is worked out here, the fixed parts written out.
local uiTheme = require("ui_theme")
local SIZES = uiTheme.hud.sizes
local SHELL_INSET = SIZES["shell-border"] + SIZES["shell-pad"]
local PANEL_W = 2 * SHELL_INSET + SIZES["rail-w"] + SIZES.gap + uiTheme.hud.paneW
local PANEL_H = SIZES["pane-h"] + 2 * SHELL_INSET
local ICON_DIMS = string.format("%dx%d", SIZES.icon, SIZES.icon)

local TYPES = {
  otherMouseDown = "otherMouseDown",
  otherMouseDragged = "otherMouseDragged",
  otherMouseUp = "otherMouseUp",
  leftMouseDown = "leftMouseDown",
  rightMouseDown = "rightMouseDown",
  flagsChanged = "flagsChanged",
  keyDown = "keyDown",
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

local function makeKeyEvent(kind, keyCode, flagsList)
  local flags = makeFlags(flagsList)
  return {
    getType = function()
      return kind
    end,
    getKeyCode = function()
      return keyCode
    end,
    getFlags = function()
      return flags
    end,
  }
end

-- hs.keycodes.map's, for the keys the module and these tests name.
local KEYCODES = { rightcmd = 54, cmd = 55, shift = 56, tab = 48, ["`"] = 50, escape = 53, up = 126, down = 125, c = 8 }

-- What the key tap answers (true: swallowed) to Left Command going down and
-- up, and to `key` pressed with `flags` held (Command alone unless given).
local function cmdDown()
  return world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.cmd, { "cmd" }))
end

local function cmdUp()
  return world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.cmd, {}))
end

local function press(key, flags)
  return world.onCmd(makeKeyEvent(TYPES.keyDown, KEYCODES[key], flags or { "cmd" }))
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
    activate = function(self)
      table.insert(world.activated, bundle)
      world.frontApp = self
    end,
  }
end

-- In front while a panel is up: hs.focus() activates Hammerspoon itself.
local HAMMERSPOON_APP = makeApp(1, "org.hammerspoon.Hammerspoon", "Hammerspoon")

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
    table.insert(world.scripts, code)
    if callback then
      local payload = world.lastPayload
      local function finish()
        callback({ rail = payload and #payload.rail or 0, pane = payload and payload.activePane or nil }, nil)
      end
      if world.deferRender and code:sub(1, 7) == "render(" then
        world.finishRender = finish
      else
        finish()
      end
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
      return { x = 0, y = 31, w = 1920, h = 962 }
    end,
  }
  return {
    configdir = repo .. "/home/.hammerspoon",
    processInfo = { bundleID = "org.hammerspoon.Hammerspoon" },
    inspect = tostring,
    alert = {
      show = function(msg, style)
        table.insert(world.alerts, msg)
        world.alertStyle = style
        note("alert: %s", msg)
      end,
    },
    keycodes = { map = KEYCODES },
    fs = {
      attributes = function()
        return world.chromeLocalState and { ino = 1, modification = 1, size = 1 } or nil
      end,
    },
    image = {
      imageFromAppBundle = function(bundle)
        table.insert(world.iconLookups, bundle)
        if world.missingIcons and world.missingIcons[bundle] then
          return nil
        end
        return {
          setSize = function(self, size)
            self.size = size
            return self
          end,
          encodeAsURLString = function(self)
            local mode = world.interfaceStyle == "Dark" and "dark" or "light"
            return string.format("data:image/png;base64,%s:%s:%dx%d", mode, bundle, self.size.w, self.size.h)
          end,
        }
      end,
    },
    window = {
      focusedWindow = function()
        return {
          screen = function()
            return screen
          end,
        }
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
      new = function(types, fn)
        local isKey = types[1] == TYPES.flagsChanged
        if isKey then
          world.onCmd = fn
          return {
            start = function()
              world.keyTapRunning = true
            end,
            stop = function()
              world.keyTapRunning = false
            end,
          }
        end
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
        if world.listFail then
          return "AltTab is not running", false, "exit", 1
        end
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
      -- render()'s payload, else the arguments of a Panel:call().
      encode = function(data)
        if data.rail then
          world.lastPayload = data
          return "{}"
        end
        return "[" .. table.concat(data, ",") .. "]"
      end,
      read = function()
        return world.chromeLocalState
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
      mainScreen = function()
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
        return world.interfaceStyle
      end,
    },
    focus = function()
      table.insert(world.calls, "focus")
      world.frontApp = HAMMERSPOON_APP
    end,
    timer = {
      secondsSinceEpoch = function()
        return world.now
      end,
      doAfter = function(seconds, fn)
        local t = { seconds = seconds, fire = fn, stopped = false }
        function t:stop()
          self.stopped = true
        end
        if seconds == 0 then
          world.listTimer = t
        elseif seconds == 1 then
          world.revealTimer = t
        elseif seconds == 0.1 then
          world.showTimer = t
        else
          error("a timer of " .. tostring(seconds) .. " s: none is expected")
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

-- Three Zathura viewers, each a process of its own with the one bundle id;
-- 503 is in front, 501 was before it.
local ZATHURA_APP = makeApp(40, "com.hovnatan.zathura.viewer", "Zathura")
local function viewerWindow(id, lastFocusOrder)
  return {
    id = id,
    title = "/Users/me/Library/CloudStorage/Drive-me/My Drive/books/paper " .. id .. ".pdf",
    appBundleId = "com.hovnatan.zathura.viewer",
    appName = "Zathura",
    lastFocusOrder = lastFocusOrder,
  }
end
local VIEWER_WINDOWS = {
  viewerWindow(503, 0),
  { id = 101, title = "[vm/api]", appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = 1 },
  viewerWindow(501, 2),
  viewerWindow(502, 3),
}

local function loadMod(opts)
  opts = opts or {}
  world = {
    now = 1000.0,
    calls = {},
    scripts = {},
    alerts = {},
    activated = {},
    posted = {},
    execs = {},
    actions = {},
    iconLookups = {},
    missingIcons = opts.missingIcons,
    interfaceStyle = opts.interfaceStyle == nil and "Dark" or opts.interfaceStyle,
    windows = opts.windows or DEFAULT_WINDOWS,
    appsByPid = { [10] = GHOSTTY_APP, [20] = CHROME_APP, [30] = SLACK_APP },
    frontApp = opts.frontApp or GHOSTTY_APP,
    underPid = opts.underPid == nil and 10 or opts.underPid,
    axError = opts.axError,
    focusFail = opts.focusFail or false,
    listFail = opts.listFail or false,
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
    chromeLocalState = opts.chromeLocalState,
    deferRender = opts.deferRender or false,
  }

  for _, name in ipairs({
    "hud",
    "cmd_switcher",
    "panel",
    "alttab",
    "chrome",
    "local_config",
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
  package.loaded.local_config = opts.localConfig or {}

  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          note("module: %s", string.format(fmt, ...))
        end, "/logs/hud"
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
  -- The badge the HUD looks up, registered by eye_breaks.lua.
  local registry = require("shortcuts_registry")
  registry.register({ id = "eye_break_due", group = "Global", keys = "⌥9", desc = "Start due eye break" })
  local mod = require("hud")
  require("cmd_switcher")
  world.navigate("didFinishNavigation")
  return mod
end

local function say(body)
  world.onMessage({ body = body })
end

-- Cmd+Tab (or `key`) held until the HUD shows: the list comes, then SHOW_DELAY
-- passes.
local function holdSwitch(key)
  cmdDown()
  eq(press(key or "tab"), true, "the switch key is swallowed")
  world.listTimer.fire()
  world.showTimer.fire()
end

-- Cmd let go with the HUD up: the page is asked what is selected, and answers
-- `pane` and `id`.
local function releaseOn(pane, id)
  eq(cmdUp(), false, "cmd up passes")
  world.listTimer.fire()
  eq(world.scripts[#world.scripts], "commit()", "the page is asked to commit")
  say({ action = "commit", pane = pane, id = id })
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
  eq(world.lastPayload.colors.mark, "#d79921", "Ghostty uses gruvbox palette")
  eq(world.lastPayload.panes.app_windows.selected, 1, "2nd window pre-selected (0-based)")
  eq(#world.lastPayload.panes.app_windows.rows, 2, "only Ghostty windows")
  -- Pointer lands 40 px inside the pane (past the shell, the rail and the gap)
  -- and vertically centered on row 2 (under the pane's border, header and
  -- padding), with both columns top-aligned inside the outer HUD frame.
  local anchorX = SHELL_INSET + SIZES["rail-w"] + SIZES.gap + 40
  local anchorY = SHELL_INSET + SIZES["pane-border"] + SIZES.header + SIZES["body-pad"] + 1.5 * SIZES.row
  eq(world.frame.x, math.floor(804 - anchorX), "anchored 40px inside pane")
  eq(world.frame.y, math.floor(402 - anchorY), "anchored vertically on row 2 middle")
  eq(world.frame.h, PANEL_H, "top-aligned panel height")

  say({ action = "painted", opening = 1 })
  eq(world.alpha, 1, "revealed on painted")

  -- Clicking low on the screen clamps to fullFrame (not frame, which reserves
  -- the Dock strip).
  mod.open({ x = 800, y = 1040 }, GHOSTTY_APP)
  eq(world.frame.y, 1080 - PANEL_H - 8, "bottom edge clamps to fullFrame minus margin")
end)

test("single-window app falls back to all_windows pane with row 2 selected", function()
  local mod = loadMod({ frontApp = SLACK_APP, underPid = 30 })
  mod.open({ x = 800, y = 400 }, SLACK_APP)
  eq(world.lastPayload.activePane, "all_windows", "single-window app falls back to all_windows")
  eq(world.lastPayload.panes.all_windows.selected, 1, "2nd overall window selected")
  eq(#world.lastPayload.panes.app_windows.rows, 1, "app_windows still holds Slack's 1 window")

  -- Ghostty is no exception.
  local oneGhostty = {
    { id = 101, title = "[vm/api]", appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = 0 },
    { id = 201, title = "Docs", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 1 },
  }
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = oneGhostty })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(world.lastPayload.activePane, "all_windows", "Ghostty with one window opens on all_windows too")
  eq(world.lastPayload.colors.mark, "#d79921", "and keeps its theme")
end)

test("plain middle-click in Chrome opens HUD immediately on release", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 600, y = 300 })), true, "down swallowed in Chrome")
  eq(world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 600, y = 300 })), true, "up swallowed in Chrome")
  world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened in Chrome")
end)

test("Chrome windows strip suffix and show prominent profile tags", function()
  local mod = loadMod({
    frontApp = CHROME_APP,
    underPid = 20,
    localConfig = { work_chrome_profile = "Profile 1", default_chrome_profile = "Default" },
    chromeLocalState = {
      profile = {
        info_cache = {
          ["Profile 1"] = { name = "alice@work.example" },
          ["Default"] = { name = "alice@personal.example" },
        },
      },
    },
    windows = {
      {
        id = 201,
        title = "Meet - standup - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 0,
      },
      {
        id = 202,
        title = "Inbox - Gmail - Google Chrome - GuestName",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 1,
      },
      {
        id = 203,
        title = "Docs - Google Chrome - Alice (alice@personal.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 2,
      },
    },
  })
  mod.open({ x = 800, y = 400 }, CHROME_APP)
  eq(world.lastPayload.activePane, "app_windows", "multi-window Chrome defaults to app_windows")
  eq(world.lastPayload.colors.mark, "#0a84ff", "non-Ghostty uses neutral palette")
  local rows = world.lastPayload.panes.app_windows.rows
  eq(rows[1].title, "Meet - standup", "tab title stripped of Chrome/profile suffix")
  eq(rows[1].tag.text, "Work", "work profile mapped to Work")
  eq(rows[1].tag.tone, "amber", "work profile amber tag")
  eq(rows[2].title, "Inbox - Gmail", "other profile tab title stripped")
  eq(rows[2].tag.text, "GuestName", "other profile keeps name")
  eq(rows[2].tag.tone, "purple", "other profile purple tag")
  eq(rows[3].title, "Docs", "personal tab title stripped")
  eq(rows[3].tag.text, "Personal", "default profile mapped to Personal")
  eq(rows[3].tag.tone, "green", "personal profile green tag")

  local allRows = world.lastPayload.panes.all_windows.rows
  eq(allRows[1].detail, "current", "All windows drops app name, marks current row")
  eq(allRows[1].tag.text, "Work", "All windows carries work profile tag")
  eq(allRows[1].tag.tone, "amber", "All windows work tag is amber")
  eq(allRows[1].tag.trailing, true, "All windows tag trails title so rows stay left-aligned")
  eq(allRows[2].detail, "", "All windows has no app-name footer on other rows")
  eq(allRows[2].tag.text, "GuestName", "All windows carries other profile tag")
  eq(allRows[2].tag.tone, "purple", "All windows other profile tag is purple")
  eq(allRows[2].tag.trailing, true, "All windows other profile tag trails")
  eq(allRows[3].detail, "", "All windows has no app-name footer on personal row")
  eq(allRows[3].tag.text, "Personal", "All windows carries personal profile tag")
  eq(allRows[3].tag.tone, "green", "All windows personal tag is green")
  eq(allRows[3].tag.trailing, true, "All windows personal tag trails")
end)

test("All windows carries app icons cached per appearance and sent only once", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(world.lastPayload.panes.app_windows.rows[1].icon, nil, "App windows rows have no app icon")
  eq(
    world.lastPayload.panes.all_windows.rows[1].icon,
    "dark:com.mitchellh.ghostty",
    "All windows rows reference dark icon key"
  )
  eq(world.lastPayload.panes.all_windows.rows[2].icon, "dark:com.google.Chrome", "Chrome row references dark icon key")
  eq(#world.iconLookups, 3, "each unique bundle encoded once despite 2 Ghostty windows")
  eq(
    world.lastPayload.icons["dark:com.mitchellh.ghostty"],
    "data:image/png;base64,dark:com.mitchellh.ghostty:" .. ICON_DIMS,
    "dark Retina PNG at the row icon's size"
  )
  eq(
    world.lastPayload.icons["dark:com.google.Chrome"],
    "data:image/png;base64,dark:com.google.Chrome:" .. ICON_DIMS,
    "Chrome dark icon sent"
  )
  eq(
    world.lastPayload.icons["dark:com.tinyspeck.slackmacgap"],
    "data:image/png;base64,dark:com.tinyspeck.slackmacgap:" .. ICON_DIMS,
    "Slack dark icon sent"
  )

  -- Second open in the same appearance: neither re-encoded nor resent.
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#world.iconLookups, 3, "no new icon lookups on second open")
  eq(world.lastPayload.icons, nil, "already-sent icons are not resent")

  -- Switching to light mode encodes and sends light variants once, then caches both.
  world.interfaceStyle = false
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(world.lastPayload.panes.all_windows.rows[1].icon, "light:com.mitchellh.ghostty", "rows switch to light key")
  eq(#world.iconLookups, 6, "light variants encoded once per bundle")
  eq(
    world.lastPayload.icons["light:com.google.Chrome"],
    "data:image/png;base64,light:com.google.Chrome:" .. ICON_DIMS,
    "Chrome light icon sent"
  )
  world.interfaceStyle = "Dark"
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#world.iconLookups, 6, "switching back to dark uses cached icons")
  eq(world.lastPayload.icons, nil, "dark icons stay cached on the page")

  -- A new app appears: only its icon is encoded and sent.
  world.windows = VIEWER_WINDOWS
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  eq(#world.iconLookups, 7, "only the newly seen bundle is encoded")
  eq(
    world.lastPayload.icons["dark:com.hovnatan.zathura.viewer"],
    "data:image/png;base64,dark:com.hovnatan.zathura.viewer:" .. ICON_DIMS,
    "new app icon sent"
  )
  eq(world.lastPayload.icons["dark:com.mitchellh.ghostty"], nil, "previously sent icon omitted")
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
  local seenKeys = {}
  for _, tile in ipairs(world.lastPayload.rail) do
    assert(type(tile.key) == "string" and #tile.key == 1, "rail tile has single-char key: " .. tile.id)
    assert(not seenKeys[tile.key], "duplicate rail key: " .. tile.key)
    seenKeys[tile.key] = true
  end
  local quick = world.lastPayload.rail[1].quick
  eq(quick.action, "eye_break_due", "the eye-break tile's quick key starts the break")
  assert(not seenKeys[quick.key], "quick key " .. quick.key .. " does not collide with rail keys")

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
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored under the break screen")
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

  -- The pick brought Chrome forward.
  world.frontApp = CHROME_APP
  world.activated = {}
  world.actions = {}
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  say({ action = "pick", pane = "eye_breaks", id = "snooze" })
  eq(world.actions[1], "eye_snooze", "eye_breaks.snooze called")
  eq(world.activated[1], "com.google.Chrome", "the app in front is restored after snooze")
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

test("single Left Command tap toggles HUD centered immediately on release", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  assert(world.keyTapRunning, "keyTap started")

  eq(cmdDown(), false, "down never swallowed")
  world.now = world.now + 0.08
  eq(cmdUp(), false, "up never swallowed")
  assert(world.listTimer, "deferred open scheduled on release")

  world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened after single Left Cmd tap")
  eq(world.frame.x, math.floor((1920 - PANEL_W) / 2), "horizontally centered")
  eq(world.frame.y, math.floor((1080 - PANEL_H) / 2), "vertically centered")

  -- A second single tap toggles it closed and restores focus.
  world.listTimer = nil
  world.now = world.now + 1.0
  cmdDown()
  world.now = world.now + 0.06
  cmdUp()
  world.listTimer.fire()
  assert(not mod.isOpen(), "closed on second single Left Cmd tap")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")
end)

test("Left Command chords, long holds, and Right Command do not open HUD", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  -- Left Cmd + C
  cmdDown()
  press("c")
  world.now = world.now + 0.08
  cmdUp()
  eq(world.listTimer, nil, "chord does not open HUD")

  -- Left Cmd + click
  cmdDown()
  world.onCmd(makeKeyEvent(TYPES.leftMouseDown, 0, { "cmd" }))
  world.now = world.now + 0.08
  cmdUp()
  eq(world.listTimer, nil, "cmd+click does not open HUD")

  -- Long hold (> 0.30s)
  cmdDown()
  world.now = world.now + 0.40
  cmdUp()
  eq(world.listTimer, nil, "long hold does not open HUD")

  -- Right Cmd (54) ignored (free for Superwhisper)
  world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.rightcmd, { "cmd" }))
  world.now = world.now + 0.06
  world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.rightcmd, {}))
  eq(world.listTimer, nil, "right Cmd does not open HUD")
  assert(not mod.isOpen(), "HUD never opened")
end)

test("Cmd+Tab held shows All windows after the delay; the page gets the steps and the release", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  -- DEFAULT_WINDOWS sorted by lastFocusOrder: 101 (0), 201 (1), 102 (2), 301 (3)
  eq(cmdDown(), false, "cmd down passes")
  eq(press("tab"), true, "Cmd+Tab swallowed")
  world.listTimer.fire()
  assert(not mod.isOpen(), "no HUD before the delay")
  eq(world.lastPayload, nil, "nothing rendered before the delay")
  -- A step before the HUD shows moves the row it opens on.
  eq(press("tab"), true, "2nd Tab swallowed")
  eq(#world.scripts, 0, "no page to tell yet")
  world.showTimer.fire()
  assert(mod.isOpen(), "HUD opened")
  eq(world.lastPayload.activePane, "all_windows", "Cmd+Tab opens all_windows")
  eq(world.lastPayload.switchMode, "⌘⇥", "Cmd+Tab sets switchMode indicator")
  eq(world.lastPayload.panes.all_windows.selected, 2, "on the 3rd window (id 102), two steps on")

  eq(press("tab"), true, "3rd Tab swallowed")
  eq(world.scripts[#world.scripts], "moveSelection(...[1])", "a step on goes to the page")
  -- Pressing Shift alone while Cmd is held steps back (AltTab behavior).
  eq(world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.shift, { "cmd", "shift" })), false, "Shift down passes")
  eq(world.scripts[#world.scripts], "moveSelection(...[-1])", "Shift down steps back")
  eq(world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.shift, { "cmd" })), false, "Shift up passes")
  local scriptCount = #world.scripts
  eq(world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.shift, { "cmd" })), false, "redundant Shift up is a no-op")
  eq(#world.scripts, scriptCount, "Shift up does not step")
  eq(press("tab", { "cmd", "shift" }), true, "Tab with Shift still steps forward (no double-back)")
  eq(world.scripts[#world.scripts], "moveSelection(...[1])", "Tab steps forward")
  eq(press("down"), true, "Down swallowed")
  eq(world.scripts[#world.scripts], "moveSelection(...[1])", "Down steps on")

  releaseOn("all_windows", "301")
  assert(not mod.isOpen(), "HUD closed on Cmd release")
  assert(world.execs[#world.execs]:find("--focus=301", 1, true), "focused what the page had selected")
  eq(press("down", {}), false, "Down passes through once the switch is over")
end)

test("Cmd+Tab with the HUD already up turns it to the switch at once", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  world.onMouse(makeMouseEvent(TYPES.otherMouseDown, { x = 700, y = 400 }))
  world.onMouse(makeMouseEvent(TYPES.otherMouseUp, { x = 700, y = 400 }))
  world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened by the click")
  eq(world.lastPayload.switchMode, nil, "not a switch yet")

  world.showTimer = nil
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  world.listTimer.fire()
  eq(world.showTimer, nil, "no delay for a HUD that is up")
  eq(world.lastPayload.activePane, "all_windows", "turned to all_windows")
  eq(world.lastPayload.switchMode, "⌘⇥", "as a switch")
  releaseOn("all_windows", "201")
  assert(world.execs[#world.execs]:find("--focus=201", 1, true), "focused what the page had selected")
end)

test("Cmd+` with the HUD up is over the windows of the app it is up over, not Hammerspoon's", function()
  local mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  -- A Left Command tap: the HUD is up, and Hammerspoon in front.
  cmdDown()
  world.now = world.now + 0.08
  cmdUp()
  world.listTimer.fire()
  assert(mod.isOpen(), "HUD opened by the tap")
  eq(world.frontApp, HAMMERSPOON_APP, "Hammerspoon is in front while it is up")

  world.now = world.now + 1.7
  cmdDown()
  eq(press("`"), true, "Cmd+` swallowed")
  world.listTimer.fire()
  eq(world.lastPayload.switchMode, "⌘`", "the HUD turns to the switch")
  eq(world.lastPayload.rail[3].label, "Zathura", "over the app the HUD is up over")
  eq(#world.lastPayload.panes.app_windows.rows, 3, "its windows")
  eq(world.lastPayload.panes.app_windows.selected, 1, "on the one before")
  releaseOn("app_windows", "501")
  assert(world.execs[#world.execs]:find("--focus=501", 1, true), "and brings that one forward")
end)

test("Cmd+` after a break started from the HUD is over the app the HUD was up over, not Hammerspoon", function()
  for _, start in ipairs({
    { action = "run", id = "eye_break_due" },
    { action = "pick", pane = "eye_breaks", id = "short" },
  }) do
    local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
    mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
    say(start)
    holdSwitch("`")
    eq(world.lastPayload.rail[3].label, "Ghostty", "over the app the HUD was up over")
    eq(#world.lastPayload.panes.app_windows.rows, 2, "its windows")
  end
end)

test("a Cmd+Tab flick focuses directly, with no HUD", function()
  -- Cmd up before the list has come.
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  eq(cmdUp(), false, "cmd up")
  world.listTimer.fire()
  eq(world.showTimer, nil, "no HUD scheduled")
  assert(world.execs[#world.execs]:find("--focus=201", 1, true), "focused 2nd window (201) directly")

  -- Cmd up after the list, within the delay; two steps on.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  press("tab")
  world.listTimer.fire()
  press("tab")
  cmdUp()
  eq(world.showTimer.stopped, true, "the HUD is called off")
  world.listTimer.fire()
  assert(world.execs[#world.execs]:find("--focus=102", 1, true), "focused 3rd window (102) directly")
  assert(not mod.isOpen(), "HUD never opened")
  eq(world.lastPayload, nil, "nothing was rendered")
end)

test("Cmd+Tab then Esc cancels switch and restores focus without switching on Cmd release", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  assert(mod.isOpen(), "HUD open")

  local execsBefore = #world.execs
  eq(press("escape"), true, "Esc swallowed")
  assert(not mod.isOpen(), "HUD closed on Esc")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")

  world.listTimer = nil
  cmdUp()
  eq(world.listTimer, nil, "Cmd release after Esc does not commit")
  eq(#world.execs, execsBefore, "AltTab --focus was not called")

  -- Esc within the delay: no HUD comes.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  cmdDown()
  press("tab")
  world.listTimer.fire()
  eq(press("escape"), true, "Esc swallowed before the HUD shows")
  eq(world.showTimer.stopped, true, "the HUD is called off")
  eq(press("down", {}), false, "Down passes through after the cancel")
end)

test("a window list that fails ends the switch: later keys pass through", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, listFail = true })
  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  world.listTimer.fire()
  eq(#world.alerts, 1, "the failed list is alerted")
  assert(not mod.isOpen(), "no HUD without a list")
  cmdUp()
  eq(press("down", {}), false, "Down passes through once the switch has failed")
  eq(press("escape", {}), false, "Esc passes through too")
end)

test("Cmd+` opens App windows", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch("`")
  assert(mod.isOpen(), "HUD open")
  eq(world.lastPayload.activePane, "app_windows", "Cmd+` opens app_windows")
  eq(world.lastPayload.switchMode, "⌘`", "Cmd+` sets switchMode indicator")
  eq(world.lastPayload.panes.app_windows.selected, 1, "2nd Ghostty window (id 102) selected")

  releaseOn("app_windows", "102")
  assert(world.execs[#world.execs]:find("--focus=102", 1, true), "focused 2nd Ghostty window")
end)

test("Cmd+` over a Zathura viewer switches among the viewers like any app's windows", function()
  -- A flick: the viewer in front before this one.
  local mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  cmdDown()
  eq(press("`"), true, "Cmd+` swallowed")
  world.listTimer.fire()
  cmdUp()
  world.listTimer.fire()
  assert(world.execs[#world.execs]:find("--focus=501", 1, true), "focused the viewer before this one")
  assert(not mod.isOpen(), "no HUD on a flick")

  -- Held: the HUD, on the viewers.
  mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = VIEWER_WINDOWS })
  holdSwitch("`")
  assert(mod.isOpen(), "HUD open over the viewer")
  eq(world.lastPayload.activePane, "app_windows", "on App windows")
  local rows = world.lastPayload.panes.app_windows.rows
  eq(#rows, 3, "every viewer is a row, though each is a process of its own")
  eq(rows[1].id .. " " .. rows[2].id .. " " .. rows[3].id, "503 501 502", "the most recent first")
  eq(rows[1].title, "paper 503.pdf", "a viewer's row is the file's name, not the path that would hide it")
  eq(world.lastPayload.panes.all_windows.rows[1].title, "paper 503.pdf", "in All windows too")
  eq(world.lastPayload.panes.all_windows.rows[2].title, "[vm/api]", "another app's title with a slash is left alone")
  eq(world.lastPayload.panes.app_windows.selected, 1, "on the viewer before this one")
  releaseOn("app_windows", "502")
  assert(world.execs[#world.execs]:find("--focus=502", 1, true), "focused the viewer the page had selected")
end)

test("a Zathura title that is no path is shown as it is", function()
  local windows = { viewerWindow(503, 0), viewerWindow(501, 1) }
  windows[1].title = "zathura"
  windows[2].title = "~/books/paper 501.pdf"
  local mod = loadMod({ frontApp = ZATHURA_APP, underPid = 40, windows = windows })
  mod.open({ x = 800, y = 400 }, ZATHURA_APP)
  local rows = world.lastPayload.panes.app_windows.rows
  eq(rows[1].title, "zathura", "a viewer with no document")
  eq(rows[2].title, "paper 501.pdf", "a path from the home directory")
end)

test("Cmd release brings forward a window or an app, and nothing else", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  releaseOn("apps", "ghostty")
  assert(not mod.isOpen(), "closed on an app row")
  eq(world.actions[1], "app:ghostty", "the app comes forward")

  -- No row selected (e.g. an empty pane): closed, focus given back.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  local execsBefore = #world.execs
  releaseOn(nil, nil)
  assert(not mod.isOpen(), "closed with nothing selected")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(#world.execs, execsBefore, "no --focus called")

  -- An eye-break choice is not run by letting go of a key.
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  releaseOn("eye_breaks", "snooze")
  assert(not mod.isOpen(), "closed on an eye-break row")
  eq(#world.actions, 0, "the choice was not run")
end)

test("a pick by mouse ends the switch while Cmd is still down", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  holdSwitch()
  say({ action = "pick", pane = "all_windows", id = "301" })
  assert(not mod.isOpen(), "closed on the pick")
  assert(world.execs[#world.execs]:find("--focus=301", 1, true), "focused the picked window")

  eq(press("down"), false, "Down passes through: the switch is over")
  local scripts = #world.scripts
  world.listTimer = nil
  cmdUp()
  eq(world.listTimer, nil, "Cmd release commits nothing")
  eq(#world.scripts, scripts, "the page is not asked")
end)

test("Cmd release while render() is still in flight cancels the HUD and focuses directly", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, deferRender = true })
  holdSwitch()
  assert(not mod.isOpen(), "render() is still in flight so HUD is not open yet")
  assert(world.finishRender, "render callback queued")

  -- Another Tab during the render window still updates the target window.
  eq(press("tab"), true, "Tab during render swallowed")
  eq(cmdUp(), false, "cmd up")
  world.listTimer.fire()
  assert(world.execs[#world.execs]:find("--focus=102", 1, true), "focused 3rd window (102) directly")
  assert(not mod.isOpen(), "HUD stays closed")

  -- When the in-flight render() callback finally arrives, it is dropped.
  world.finishRender()
  assert(not mod.isOpen(), "late render() does not leave HUD stuck open")
end)

test("flicking Cmd+` on a 0-window app while HUD is open closes the HUD", function()
  local mod = loadMod({ frontApp = SLACK_APP, underPid = 30, windows = {} })
  mod.open({ x = 800, y = 400 }, SLACK_APP)
  assert(mod.isOpen(), "HUD open")

  cmdDown()
  eq(press("`"), true, "Cmd+` swallowed")
  cmdUp()
  world.listTimer.fire()
  assert(not mod.isOpen(), "HUD closed after 0-window flick")
  eq(world.activated[1], "com.tinyspeck.slackmacgap", "previous app restored")
end)

test("a flick with the HUD open whose window does not come forward gives the keyboard back", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, focusFail = true })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)

  cmdDown()
  eq(press("tab"), true, "Cmd+Tab swallowed")
  cmdUp()
  world.listTimer.fire()
  assert(not mod.isOpen(), "HUD closed")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(#world.alerts, 1, "failure alerted")
end)

test("a reload with the HUD up gives the keyboard back", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  _G.hs.shutdownCallback()
  assert(not mod.isOpen(), "closed")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app restored")
  eq(world.deleted, 1, "webview deleted")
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
  eq(world.keyTapRunning, false, "keyTap stopped on shutdown")
  eq(world.deleted, 1, "webview deleted on shutdown")
  assert(prevCalled, "previous shutdownCallback chained")
end)

test("a toast takes the HUD palette of the app in front and the appearance; its tone is the border", function()
  loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  local toast = require("toast")

  toast.show("over Ghostty", { tone = "accent" })
  eq(world.alertStyle.textSize, uiTheme.font.toast, "the type scale's toast font")
  eq(world.alertStyle.fillColor.hex, "#1d2021", "gruvbox dark fill over Ghostty")
  eq(world.alertStyle.strokeColor.hex, "#d79921", "gruvbox dark accent border")

  world.frontApp = CHROME_APP
  world.interfaceStyle = false
  toast.show("over Chrome", { tone = "red" })
  eq(world.alertStyle.fillColor.hex, "#e8e8ed", "neutral light fill over Chrome")
  eq(world.alertStyle.strokeColor.hex, "#d93025", "neutral light red border")

  eq(pcall(toast.show, "bogus theme", { theme = "bogus" }), false, "unknown theme raises loudly")
  eq(pcall(toast.show, "bogus tone", { tone = "bogus" }), false, "unknown tone raises loudly")
end)

if failures > 0 then
  note("FAILED: %d scenario(s)", failures)
  os.exit(1)
end
note("ALL PASSED")
