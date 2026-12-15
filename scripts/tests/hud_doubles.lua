-- The Hammerspoon doubles the HUD tests run hud.lua and cmd_switcher.lua on:
-- events, apps, the webview and hs itself. M.world is the state they share
-- with the test, which hud_harness.lua's loadMod makes anew for each.
local repo = assert(arg[1], "pass the repo path")

local M = {}

-- What a double says goes to the test's log, through hud_harness.lua.
local function note(...)
  M.note(...)
end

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
      table.insert(M.world.posted, {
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
local KEYCODES = {
  rightcmd = 54,
  cmd = 55,
  shift = 56,
  tab = 48,
  ["`"] = 50,
  escape = 53,
  up = 126,
  down = 125,
  c = 8,
  s = 1,
  ["1"] = 18,
  ["2"] = 19,
  ["3"] = 20,
}

-- What the key tap answers (true: swallowed) to Left Command going down and
-- up, and to `key` pressed with `flags` held (Command alone unless given).
local function cmdDown()
  return M.world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.cmd, { "cmd" }))
end

local function cmdUp()
  return M.world.onCmd(makeKeyEvent(TYPES.flagsChanged, KEYCODES.cmd, {}))
end

local function press(key, flags)
  return M.world.onCmd(makeKeyEvent(TYPES.keyDown, KEYCODES[key], flags or { "cmd" }))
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
      table.insert(M.world.activated, bundle)
      M.world.frontApp = self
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
    "level",
    "behavior",
  }) do
    view[name] = function(self)
      return self
    end
  end
  function view.shadow(self, value)
    M.world.shadow = value
    return self
  end
  -- The page as panel.lua hands it over, for the checks on what it holds.
  function view.html(self, page)
    M.world.html = page
    return self
  end
  function view.frame(self, value)
    M.world.frame = value
    return self
  end
  function view.navigationCallback(self, fn)
    M.world.navigate = fn
    return self
  end
  function view.windowCallback(self, fn)
    M.world.onWindow = fn
    return self
  end
  function view.alpha(self, value)
    table.insert(M.world.calls, "alpha " .. value)
    M.world.alpha = value
    return self
  end
  function view.show(self)
    table.insert(M.world.calls, "show")
    return self
  end
  function view.hide(self)
    table.insert(M.world.calls, "hide")
    return self
  end
  function view.delete(self)
    M.world.deleted = (M.world.deleted or 0) + 1
    return self
  end
  function view.evaluateJavaScript(_, code, callback)
    table.insert(M.world.calls, code:match("^%w+"))
    table.insert(M.world.scripts, code)
    if callback then
      local payload = M.world.lastPayload
      local function finish()
        callback({ rail = payload and #payload.rail or 0, pane = payload and payload.activePane or nil }, nil)
      end
      if M.world.deferRender and code:sub(1, 7) == "render(" then
        M.world.finishRender = finish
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
        table.insert(M.world.alerts, msg)
        M.world.alertStyle = style
        note("alert: %s", msg)
      end,
    },
    keycodes = { map = KEYCODES },
    fs = {
      attributes = function()
        return M.world.chromeLocalState and { ino = 1, modification = 1, size = 1 } or nil
      end,
    },
    image = {
      imageFromAppBundle = function(bundle)
        table.insert(M.world.iconLookups, bundle)
        if M.world.missingIcons and M.world.missingIcons[bundle] then
          return nil
        end
        return {
          setSize = function(self, size)
            self.size = size
            return self
          end,
          encodeAsURLString = function(self)
            local mode = M.world.interfaceStyle == "Dark" and "dark" or "light"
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
          M.world.onCmd = fn
          return {
            start = function()
              M.world.keyTapRunning = true
            end,
            stop = function()
              M.world.keyTapRunning = false
            end,
          }
        end
        M.world.onMouse = fn
        return {
          start = function()
            M.world.tapRunning = true
          end,
          stop = function()
            M.world.tapRunning = false
          end,
        }
      end,
    },
    axuielement = {
      systemWideElement = function()
        return {
          setTimeout = function(_, secs)
            M.world.axTimeout = secs
          end,
          elementAtPosition = function()
            if M.world.axError then
              return nil, M.world.axError
            end
            if M.world.underPid == nil then
              return nil, nil
            end
            return {
              pid = function()
                return M.world.underPid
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
        return M.world.appsByPid[pid]
      end,
      frontmostApplication = function()
        return M.world.frontApp
      end,
      pathForBundleID = function(bundle)
        return M.world.appPaths[bundle]
      end,
    },
    execute = function(cmd)
      table.insert(M.world.execs, cmd)
      error("unexpected hs.execute: " .. cmd)
    end,
    -- windowd, the daemon: a message is noted in world.asked ("list",
    -- "focus 301"), and answered as world says, the windows in the order of
    -- their lastFocusOrder, the first the current one unless world.noCurrent.
    -- The reply is the table itself, which decode hands back.
    -- world.duringAsk, if set, runs once while the daemon is asked: the real
    -- port runs taps and timers as it waits.
    ipc = {
      remotePort = function()
        return {
          isValid = function()
            return true
          end,
          sendMessage = function(_, body, id)
            table.insert(M.world.asked, id == 1 and "list" or "focus " .. body)
            local during = M.world.duringAsk
            if during then
              M.world.duringAsk = nil
              during(id)
            end
            if id == 1 and M.world.listFail then
              return true, { ok = false, error = "windowd has no Accessibility permission" }
            end
            if id == 2 and M.world.focusFail then
              return true, { ok = false, error = "window " .. body .. " has closed" }
            end
            local windows = { table.unpack(M.world.windows) }
            table.sort(windows, function(a, b)
              return a.lastFocusOrder < b.lastFocusOrder
            end)
            for i, window in ipairs(windows) do
              window.isCurrent = i == 1 and not M.world.noCurrent
            end
            return true, { ok = true, windows = windows, searching = M.world.searching }
          end,
        }
      end,
    },
    settings = {
      get = function(key)
        return M.world.settings[key]
      end,
      set = function(key, value)
        M.world.settings[key] = value
      end,
    },
    json = {
      decode = function(reply)
        if type(reply) == "table" then
          return reply
        end
        if type(reply) == "string" and M.world.jsonDecodeMap and M.world.jsonDecodeMap[reply] then
          return M.world.jsonDecodeMap[reply]
        end
        error("not JSON: " .. tostring(reply))
      end,
      -- render()'s payload, else the arguments of a Panel:call().
      encode = function(data)
        if data.rail then
          M.world.lastPayload = data
          return "{}"
        end
        M.world.lastCallArgs = data
        local parts = {}
        for i, v in ipairs(data) do
          parts[i] = type(v) == "table" and "{}" or v
        end
        return "[" .. table.concat(parts, ",") .. "]"
      end,
      read = function()
        return M.world.chromeLocalState
      end,
    },
    webview = {
      usercontent = {
        new = function()
          return {
            setCallback = function(_, fn)
              M.world.onMessage = fn
            end,
            injectScript = function(_, script)
              M.world.injected = script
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
        return M.world.interfaceStyle
      end,
    },
    focus = function()
      table.insert(M.world.calls, "focus")
      M.world.frontApp = HAMMERSPOON_APP
    end,
    timer = {
      secondsSinceEpoch = function()
        return M.world.now
      end,
      doAfter = function(seconds, fn)
        local t = { seconds = seconds, fire = fn, stopped = false }
        function t:stop()
          self.stopped = true
        end
        if seconds == 0 then
          M.world.listTimer = t
        elseif seconds == 1 then
          M.world.revealTimer = t
        elseif seconds == 0.1 then
          M.world.showTimer = t
        else
          error("a timer of " .. tostring(seconds) .. " s: none is expected")
        end
        return t
      end,
    },
  }
end

local REX_APP = makeApp(10, "com.superlogical.rex", "Rex")
local GHOSTTY_APP = makeApp(50, "com.mitchellh.ghostty", "Ghostty")
local CHROME_APP = makeApp(20, "com.google.Chrome", "Google Chrome")
local SLACK_APP = makeApp(30, "com.tinyspeck.slackmacgap", "Slack")

local DEFAULT_WINDOWS = {
  { id = 101, title = "vm/api", appBundleId = "com.superlogical.rex", appName = "Rex", lastFocusOrder = 0 },
  { id = 102, title = "~/.dotfiles", appBundleId = "com.superlogical.rex", appName = "Rex", lastFocusOrder = 2 },
  { id = 201, title = "Docs", appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = 1 },
  { id = 301, title = "Slack", appBundleId = "com.tinyspeck.slackmacgap", appName = "Slack", lastFocusOrder = 3 },
}

-- Windows by id, the most recently focused first: 1xx are Rex's, 2xx
-- Chrome's and 3xx Slack's.
local APP_OF_HUNDRED = {
  { bundle = "com.superlogical.rex", name = "Rex" },
  { bundle = "com.google.Chrome", name = "Google Chrome" },
  { bundle = "com.tinyspeck.slackmacgap", name = "Slack" },
}
local function recentWindows(...)
  local windows = {}
  for order, id in ipairs({ ... }) do
    local app = assert(APP_OF_HUNDRED[id // 100], "recentWindows: no app for window " .. id)
    windows[order] =
      { id = id, title = "w" .. id, appBundleId = app.bundle, appName = app.name, lastFocusOrder = order - 1 }
  end
  return windows
end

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
  { id = 101, title = "vm/api", appBundleId = "com.superlogical.rex", appName = "Rex", lastFocusOrder = 1 },
  viewerWindow(501, 2),
  viewerWindow(502, 3),
}

-- A window as chrome_extensions/hud/ reports it, and a profile's snapshot of
-- such windows, for chrome_tabs.lua.
local function snapshotWindow(opts)
  return {
    id = opts.id or 1,
    incognito = opts.incognito or false,
    minimized = opts.minimized or false,
    fullscreen = opts.fullscreen or false,
    focused = opts.focused or false,
    activeTabTitle = opts.activeTabTitle or "",
    activeTabAudible = opts.activeTabAudible or false,
    anyTabAudible = opts.anyTabAudible or opts.activeTabAudible or false,
    activeTabGroup = opts.activeTabGroup,
    groups = opts.groups or {},
  }
end
local function snapshot(profileKey, windows, sentAt)
  return { version = 3, profileKey = profileKey, sentAt = sentAt or 1700000000000, windows = windows }
end

M.TYPES = TYPES
M.PROPS = PROPS
M.makeFlags = makeFlags
M.makeMouseEvent = makeMouseEvent
M.makeKeyEvent = makeKeyEvent
M.KEYCODES = KEYCODES
M.cmdDown = cmdDown
M.cmdUp = cmdUp
M.press = press
M.makeApp = makeApp
M.HAMMERSPOON_APP = HAMMERSPOON_APP
M.viewDouble = viewDouble
M.stubHs = stubHs
M.REX_APP = REX_APP
M.GHOSTTY_APP = GHOSTTY_APP
M.CHROME_APP = CHROME_APP
M.SLACK_APP = SLACK_APP
M.DEFAULT_WINDOWS = DEFAULT_WINDOWS
M.recentWindows = recentWindows
M.ZATHURA_APP = ZATHURA_APP
M.viewerWindow = viewerWindow
M.VIEWER_WINDOWS = VIEWER_WINDOWS
M.snapshotWindow = snapshotWindow
M.snapshot = snapshot

return M
