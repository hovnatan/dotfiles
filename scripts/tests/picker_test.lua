-- picker.lua, the real module and page text, against Hammerspoon doubles:
--
--   test --show()--> real picker.lua --> doubled webview, its calls in world.calls
--   test --say()---> the page's messages, as the content callback gets them
--   test --expire()--> the doubled timer, as if the page never answered
--
-- The frames themselves cannot be doubled: that an opaque panel shows the new
-- rows was measured on a real panel (the top of picker.lua).
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. repo .. "/scripts/tests/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

-- What the module did, for the asserts.
local world

local function viewDouble()
  local view = {}
  -- Every setter chains, as hs.webview's do; those the asserts read are noted.
  for _, name in ipairs({
    "windowStyle",
    "allowTextEntry",
    "transparent",
    "level",
    "behavior",
    "html",
  }) do
    view[name] = function(self)
      return self
    end
  end
  function view.shadow(self, value)
    world.shadow = value
    return self
  end
  function view.frame(self, value)
    table.insert(world.calls, "frame")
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
    table.insert(world.calls, "delete")
    world.deleted = (world.deleted or 0) + 1
    return self
  end
  function view.evaluateJavaScript(_, code, callback)
    table.insert(world.calls, code:match("^%w+"))
    table.insert(world.scripts, code)
    if callback then
      if world.deferEval then
        table.insert(world.pendingEvals, function()
          callback(world.rendered or 1, nil)
        end)
      else
        callback(world.rendered or 1, nil)
      end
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

local function stubHs()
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
    webview = {
      usercontent = {
        new = function()
          return {
            setCallback = function(_, fn)
              world.onMessage = fn
            end,
            injectScript = function(_, script)
              world.injected = script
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
      mainScreen = function()
        return "mainScreen"
      end,
      allScreens = function()
        local bounds = { x = 0, y = 0, w = 1920, h = 1080 }
        return {
          {
            fullFrame = function()
              return bounds
            end,
            frame = function()
              return bounds
            end,
          },
        }
      end,
    },
    host = {
      interfaceStyle = function()
        return "Dark"
      end,
    },
    json = {
      encode = function()
        return "{}"
      end,
    },
    application = {
      frontmostApplication = function()
        return app("com.mitchellh.ghostty")
      end,
    },
    focus = function() end,
    timer = {
      doAfter = function(seconds, fn)
        local timer = { seconds = seconds, fn = fn, running = true }
        function timer.stop(self)
          self.running = false
        end
        world.timer = timer
        table.insert(world.timers, timer)
        return timer
      end,
    },
  }
end

local function load()
  world = {
    alerts = {},
    calls = {},
    scripts = {},
    activated = {},
    cancelled = 0,
    picked = {},
    timers = {},
    pendingEvals = {},
  }
  for _, name in ipairs({ "picker", "panel", "failure", "event_log", "shutdown", "panel_glass" }) do
    package.loaded[name] = nil
  end
  package.loaded.panel_glass = require("panel_glass_double").new(world)
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          note("module: " .. fmt, ...)
        end, "/logs/picker"
      end,
    }
  end
  _G.hs = stubHs()
  local p = require("picker").new({
    onPick = function(id)
      table.insert(world.picked, id)
    end,
    onCancel = function()
      world.cancelled = world.cancelled + 1
    end,
  })
  world.navigate("didFinishNavigation")
  return p
end

local function open(p)
  p:show({ { id = "1", title = "a", detail = "" } }, { at = { x = 700, y = 500 }, selected = 1 })
end

local function say(body)
  world.onMessage({ body = body })
end

-- The time limit runs out, its errors caught as Hammerspoon's timers would.
local function expire()
  assert(world.timer.running, "no time limit running")
  world.timer.running = false
  world.timer.fn()
end

-- `name`'s place in the calls so far, the last such.
local function placeOf(name)
  local place
  for i, call in ipairs(world.calls) do
    if call == name then
      place = i
    end
  end
  return place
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

test("an opening comes up transparent, after its rows are in the page", function()
  local p = load()
  open(p)
  assert(placeOf("frame") < placeOf("render"), "the rows went in before the panel had its size")
  assert(placeOf("render") < placeOf("alpha 0"), "transparent before the rows went in")
  assert(placeOf("alpha 0") < placeOf("show"), "shown opaque, with the last opening's frame")
  assert(placeOf("show") < placeOf("whenPainted"), "asked before showing, when no frame comes")
  assert(world.alpha == 0, "seen before it painted")
end)

test("it is made opaque when its page has painted, and the limit stops", function()
  local p = load()
  open(p)
  say({ action = "painted", opening = 1 })
  assert(world.alpha == 1, "not revealed")
  assert(not world.timer.running, "the limit would still close it")
end)

test("each opening is waited for anew", function()
  local p = load()
  open(p)
  say({ action = "painted", opening = 1 })
  say({ action = "pick", id = "1" })
  open(p)
  assert(world.alpha == 0, "the second opening is seen at once, with the first one's frame")
  assert(world.scripts[#world.scripts] == "whenPainted(2)", world.scripts[#world.scripts])
end)

test("an earlier opening's painted does not reveal this one", function()
  local p = load()
  open(p)
  say({ action = "cancel" })
  open(p)
  say({ action = "painted", opening = 1 })
  assert(world.alpha == 0, "revealed by a frame of the last opening")
  assert(world.timer.running, "the limit stopped for nothing")
end)

test("a painted after closing is dropped", function()
  local p = load()
  open(p)
  say({ action = "cancel" })
  say({ action = "painted", opening = 1 })
  assert(world.alpha == 0, "revealed a closed panel")
  assert(#world.alerts == 0, "alerted: " .. tostring(world.alerts[1]))
end)

test("closing stops the limit, so it cannot close a later moment's panel", function()
  local p = load()
  open(p)
  say({ action = "cancel" })
  assert(not world.timer.running, "still running")
end)

test("a page that never paints gives the keyboard back, and says so", function()
  local p = load()
  open(p)
  assert(world.timer.seconds <= 1, "the keyboard held unseen too long: " .. world.timer.seconds)
  expire()
  assert(placeOf("hide"), "still up, unseen, with the keyboard")
  assert(world.activated[1] == "com.mitchellh.ghostty", "the keyboard stayed with the hidden panel")
  assert(world.cancelled == 1, "onCancel not told")
  assert(#world.alerts == 1, "alerted " .. #world.alerts .. " times")
  assert(world.alerts[1]:find("did not paint", 1, true), world.alerts[1])
  assert(p.panel.open == false, "still open")
end)

test("a message the module does not know is alerted", function()
  local p = load()
  open(p)
  say({ action = "repaint" })
  assert(world.alerts[1]:find("does not know", 1, true), tostring(world.alerts[1]))
end)

test("a right-click in the page is kept from WebKit's own menu", function()
  load()
  assert(world.injected.injectionTime == "documentStart", "not in place before the page can be clicked")
  assert(
    world.injected.source:find("addEventListener('contextmenu', (e) => e.preventDefault()", 1, true),
    world.injected.source
  )
end)

-- `-->` in the page's header comment ended it there, and the rest became text
-- above the rows, 72 px of it (2026-11-06).
test("the page's header comment ends once, at its end", function()
  local f = assert(io.open(repo .. "/home/.hammerspoon/picker.html"))
  local page = f:read("a")
  f:close()
  local header = assert(page:match("^(.-)<html>"), "no <html> in the page")
  local _, ends = header:gsub("%-%->", "")
  assert(ends == 1, "the comment is closed " .. ends .. " times")
end)

test("the panel is centered on the screen the point is on", function()
  local p = load()
  world.rendered = 2
  p:show(
    { { id = "1", title = "a", detail = "" }, { id = "2", title = "b", detail = "" } },
    { at = { x = 100, y = 100 }, selected = 1 }
  )
  local sizes = require("ui_theme").picker.sizes
  local expectedW = math.floor(1920 * 0.32)
  local expectedH = 2 * sizes.pad + 2 * sizes.row
  assert(world.frame.x == math.floor((1920 - expectedW) / 2), "x: " .. tostring(world.frame.x))
  assert(world.frame.y == math.floor((1080 - expectedH) / 2), "y: " .. tostring(world.frame.y))
end)

test("overlapping show() calls drop stale render callbacks and stop earlier reveal timers", function()
  local p = load()
  open(p)
  local firstTimer = world.timers[1]
  assert(firstTimer.running, "first reveal timer running")
  -- Same caller re-opens before painted: first reveal timer must stop.
  open(p)
  assert(not firstTimer.running, "first reveal timer leaked on re-open")
  assert(world.timers[2].running, "second reveal timer running")
  say({ action = "painted", opening = 2 })
  assert(not world.timers[2].running, "second reveal timer stopped on paint")

  -- Two show() calls while evaluateJavaScript is still in flight: stale first callback ignored.
  world.deferEval = true
  open(p)
  open(p)
  assert(#world.pendingEvals == 2, "expected two deferred render callbacks")
  world.pendingEvals[1]() -- stale
  assert(#world.timers == 2, "stale render callback should not show or arm a reveal timer")
  world.pendingEvals[2]() -- current
  assert(#world.timers == 3 and world.timers[3].running, "current render callback armed reveal timer")
  assert(#world.alerts == 0, "unexpected alert: " .. tostring(world.alerts[1]))
end)

test("glass backdrop tracks the panel lifecycle from attach through shutdown", function()
  local p = load()
  assert(
    world.glassRadius == require("ui_theme").picker.sizes["shell-radius"],
    "the glass is rounded as the page's #list is"
  )
  assert(world.shadow == false, "webview drops its shadow so glass draws one shadow")
  open(p)
  assert(placeOf("backdrop:alpha 0") < placeOf("backdrop:show"), "backdrop shown transparent")
  assert(placeOf("show") < placeOf("backdrop:show"), "backdrop attaches after parent shows")
  assert(world.backdropAlpha == 0, "backdrop unseen before paint")
  say({ action = "painted", opening = 1 })
  assert(world.backdropAlpha == 1, "backdrop revealed on paint")
  assert(placeOf("backdrop:alpha 1") < placeOf("alpha 1"), "backdrop revealed with page")

  -- Re-opening while open syncs the backdrop frame immediately.
  open(p)
  assert(placeOf("backdrop:syncFrame"), "backdrop frame synced on open re-show")
  say({ action = "cancel" })
  assert(placeOf("backdrop:hide") < placeOf("hide"), "backdrop hidden before view")

  hs.shutdownCallback()
  assert(world.backdropDeleted == 1 and world.deleted == 1, "both backdrop and view deleted")
  assert(placeOf("backdrop:delete") < placeOf("delete"), "backdrop deleted before view")
end)

note("%d failed", failures)
os.exit(failures == 0 and 0 or 1)
