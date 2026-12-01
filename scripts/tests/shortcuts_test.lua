-- shortcuts_registry.lua and shortcuts.lua against Hammerspoon doubles:
--
--   registry --formatCombo / bind / register / list--> grouping + live fallback
--   shortcuts --toggle() / painted / close / focusChange / expire / shutdown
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
      local count = world.lastEncodedCount or 1
      local height = world.renderHeight or 420
      callback({ count = count, height = height }, nil)
    end
  end
  return view
end

local function app(bundle)
  return {
    bundleID = function()
      return bundle
    end,
    activate = function()
      table.insert(world.activated, bundle)
    end,
  }
end

local function makeScreen(bounds)
  return {
    fullFrame = function()
      return bounds
    end,
    frame = function()
      return bounds
    end,
  }
end

local function stubHs()
  local screen = makeScreen({ x = 0, y = 0, w = 1920, h = 1080 })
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
    hotkey = {
      bind = function(mods, key, pressedFn, releasedFn)
        if world.failBind then
          return nil
        end
        local hk = {
          mods = mods,
          key = key,
          idx = "⌥" .. key:upper(),
          press = pressedFn,
          release = releasedFn,
        }
        table.insert(world.bound, hk)
        return hk
      end,
      getHotkeys = function()
        return world.liveHotkeys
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
    window = {
      focusedWindow = function()
        return {
          screen = function()
            return screen
          end,
        }
      end,
    },
    mouse = {
      absolutePosition = function()
        return { x = 100, y = 100 }
      end,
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
    host = {
      interfaceStyle = function()
        return world.style or "Dark"
      end,
    },
    json = {
      encode = function(data)
        world.lastEncoded = data
        local n = 0
        for _, g in ipairs(data.groups or {}) do
          n = n + #g.items
        end
        world.lastEncodedCount = n
        return "{}"
      end,
    },
    application = {
      frontmostApplication = function()
        return app(world.front)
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
        world.revealTimer = t
        return t
      end,
    },
  }
end

local function loadAll(opts)
  opts = opts or {}
  world = {
    calls = {},
    alerts = {},
    activated = {},
    bound = {},
    liveHotkeys = opts.liveHotkeys or {},
    front = opts.front or "com.mitchellh.ghostty",
    failBind = opts.failBind or false,
    renderHeight = opts.renderHeight or 420,
  }
  for _, name in ipairs({ "shortcuts", "shortcuts_registry", "panel", "event_log", "failure" }) do
    package.loaded[name] = nil
  end
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          note("module: %s", string.format(fmt, ...))
        end, "/logs/shortcuts"
      end,
    }
  end
  _G.hs = stubHs()
  local registry = require("shortcuts_registry")
  if opts.setupRegistry then
    opts.setupRegistry(registry)
  end
  local mod = require("shortcuts")
  world.navigate("didFinishNavigation")
  return mod, registry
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

-- --- registry tests -----------------------------------------------------------

test("formatCombo normalizes modifiers in macOS order and key casing", function()
  local _, reg = loadAll()
  eq(reg.formatCombo({ "alt" }, "m"), "⌥M", "alt+m")
  eq(reg.formatCombo({ "alt" }, "/"), "⌥/", "alt+/")
  eq(reg.formatCombo({ "cmd", "shift", "ctrl", "alt" }, "escape"), "⌃⌥⇧⌘Esc", "all mods + escape")
  eq(reg.formatCombo({ "command", "option" }, "f5"), "⌥⌘F5", "aliases + f-key")
  local ok = pcall(reg.formatCombo, { "hyper" }, "a")
  assert(not ok, "unknown modifier must fail loudly")
end)

test("register validates required fields; keysFor finds an entry by its unique id", function()
  local _, reg = loadAll()
  reg.reset()
  reg.register({ id = "rshot", group = "Ghostty", keys = "⌃V", desc = "Upload clipboard image" })
  eq(reg.keysFor("rshot"), "⌃V", "keysFor")
  local ok = pcall(reg.register, { id = "rshot", group = "Ghostty", keys = "⌃B", desc = "x" })
  assert(not ok, "a second entry with the same id must fail loudly")
  ok = pcall(reg.keysFor, "missing")
  assert(not ok, "keysFor an unknown id must fail loudly")
  ok = pcall(reg.register, { group = "Ghostty", keys = "", desc = "x" })
  assert(not ok, "empty keys must fail loudly")
end)

test("bind skips registration when hs.hotkey.bind returns nil", function()
  local _, reg = loadAll()
  reg.reset()
  world.failBind = true
  local hk = reg.bind({ "alt" }, "9", { group = "Global", desc = "Break" }, function() end)
  eq(hk, nil, "failed bind returns nil")
  eq(#reg.list({}), 0, "failed bind not registered")
end)

test("list orders groups by first registration and appends unbound live hotkeys under Other", function()
  local _, reg = loadAll()
  reg.reset()
  reg.register({ group = "Dock", keys = "Click active icon", desc = "Cycle windows" })
  reg.register({ group = "Apps", keys = "⌥1", desc = "Chrome" })
  reg.register({ group = "Custom", keys = "⌘K", desc = "Custom action" })
  local mic = reg.bind({ "alt" }, "m", { group = "Global", desc = "Mic mute" }, function() end)

  local groups = reg.list({
    mic, -- bound through bind()
    { idx = "⌃⌘L", msg = "⌃⌘L: Local private hotkey" }, -- unregistered with msg
    { idx = "⌥X", msg = "" }, -- unregistered without msg
  })
  eq(#groups, 5, "Dock, Apps, Custom, Global, Other")
  eq(groups[1].name, "Dock", "1st group")
  eq(groups[2].name, "Apps", "2nd group")
  eq(groups[3].name, "Custom", "3rd group")
  eq(groups[4].name, "Global", "4th group")
  eq(groups[5].name, "Other", "5th group")
  eq(#groups[5].items, 2, "only unregistered hotkeys in Other")
  eq(groups[5].items[1].keys, "⌃⌘L", "unregistered key 1")
  eq(groups[5].items[1].desc, "Local private hotkey", "prefix stripped from msg")
  eq(groups[5].items[2].keys, "⌥X", "unregistered key 2")
  eq(groups[5].items[2].desc, "(unlabeled hotkey)", "fallback label")
end)

-- --- overlay lifecycle tests --------------------------------------------------

test("Option+/ opens transparent, sizes to content height, and reveals on painted", function()
  local mod = loadAll({
    renderHeight = 500,
    setupRegistry = function(reg)
      reg.register({ group = "Apps", keys = "⌥1", desc = "Chrome" })
    end,
  })
  eq(#world.bound, 1, "Option+/ bound")
  eq(world.bound[1].key, "/", "bound key")

  world.bound[1].press()
  assert(mod.isOpen(), "open after press")
  eq(world.alpha, 0, "transparent until painted")
  eq(world.frame.w, 520, "panel width")
  eq(world.frame.h, 500, "panel height matches rendered content")
  eq(world.frame.x, 700, "horizontally centered")
  eq(world.frame.y, 290, "vertically centered")
  eq(table.concat(world.calls, ","), "render,alpha 0,focus,show,whenPainted", "anti-flash call sequence")

  say({ action = "painted", opening = 1 })
  eq(world.alpha, 1, "opaque after painted")
  assert(world.revealTimer.stopped, "reveal timer cancelled")
end)

test("Option+/ again closes the overlay and restores the previous app", function()
  local mod = loadAll({ front = "com.mitchellh.ghostty" })
  world.bound[1].press()
  say({ action = "painted", opening = 1 })
  assert(mod.isOpen(), "open")

  world.bound[1].press()
  assert(not mod.isOpen(), "closed on second press")
  eq(world.activated[1], "com.mitchellh.ghostty", "previous app reactivated")
end)

test("Esc (close message) closes and restores the previous app; focus loss does not reactivate", function()
  local mod = loadAll({ front = "com.microsoft.VSCode" })
  mod.show()
  say({ action = "painted", opening = 1 })
  say({ action = "close" })
  assert(not mod.isOpen(), "closed after close message")
  eq(world.activated[1], "com.microsoft.VSCode", "reactivated on Esc")

  world.activated = {}
  mod.show()
  say({ action = "painted", opening = 2 })
  world.onWindow("focusChange", nil, false)
  assert(not mod.isOpen(), "closed on focus loss")
  eq(#world.activated, 0, "no reactivation on focus loss")
end)

test("unpainted panel times out, closes, restores focus, and alerts", function()
  local mod = loadAll({ front = "com.mitchellh.ghostty" })
  mod.show()
  assert(mod.isOpen(), "open while waiting for paint")

  world.revealTimer.fire()
  assert(not mod.isOpen(), "closed on reveal timeout")
  eq(world.activated[1], "com.mitchellh.ghostty", "keyboard returned")
  assert(#world.alerts == 1 and world.alerts[1]:find("did not paint", 1, true), "alert raised")
end)

test("panel height clamps to 85% of screen height for long lists", function()
  local mod = loadAll({ renderHeight = 2000 })
  mod.show()
  eq(world.frame.h, math.floor(1080 * 0.85), "clamped to 85% of screen height")
end)

test("shutdown deletes webview and chains previous shutdownCallback", function()
  local prevCalled = false
  loadAll({
    setupRegistry = function()
      _G.hs.shutdownCallback = function()
        prevCalled = true
      end
    end,
  })
  _G.hs.shutdownCallback()
  eq(world.deleted, 1, "webview deleted")
  assert(prevCalled, "previous shutdownCallback chained")
end)

if failures > 0 then
  note("FAILED: %d scenario(s)", failures)
  os.exit(1)
end
note("ALL PASSED")
