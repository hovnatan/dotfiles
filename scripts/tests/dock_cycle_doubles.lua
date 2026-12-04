-- Hammerspoon doubles and the helpers of dock_cycle_test.lua: the Dock's
-- icons and observer, the tap, timers and windowd's port, with `world`
-- holding what the module did, for the asserts.
local repo = assert(arg[1], "pass the repo path")
-- The module's own requires that are not stubbed (windowd.lua, failure.lua)
-- load as is.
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

local CHROME = "com.google.Chrome"
local MOUSE_DOWN, MOUSE_UP = 1, 2

-- What the module did, for the asserts. One table for the whole run, which
-- load() empties and fills, so a test file keeps `world` as a local.
local world = {}

-- A Dock icon as accessibility gives it: of an app unless `subrole` says,
-- its top at `y`, else where the Dock being up puts it. The frames are this
-- Mac's, on its 1920 x 1080 screen (2026-11-18).
local UP, HIDDEN = 994, 1085
local function icon(path, x, y, subrole)
  return {
    AXSubrole = subrole or "AXApplicationDockItem",
    AXURL = path and { filePath = path },
    AXFrame = { x = x, y = y or UP, w = 65, h = 81 },
  }
end

local CHROME_PATH = "/Applications/Google Chrome.app"
local CHROME_ICON = icon(CHROME_PATH, 848)
local CHROME_ICON_HIDDEN = icon(CHROME_PATH, 848, HIDDEN)
local SLACK_ICON = icon("/Applications/Slack.app", 913)

-- Where the pointer is: on Chrome's icon, on Slack's, and in a window.
local ON_CHROME = { x = 880, y = 1040 }
local ON_SLACK = { x = 945, y = 1040 }
local IN_WINDOW = { x = 880, y = 500 }

local function app(bundle, path)
  return {
    bundleID = function()
      return bundle
    end,
    path = function()
      return path
    end,
    name = function()
      return bundle
    end,
  }
end

local function stubHs()
  -- The Dock's list of icons: what it has selected is read at each ask.
  local list = setmetatable({}, {
    __index = function(_, key)
      if key == "AXRole" then
        return "AXList"
      elseif key == "AXOrientation" then
        return world.orientation
      elseif key == "AXSelectedChildren" then
        world.axSelectedReads = (world.axSelectedReads or 0) + 1
        return world.selected and { world.selected } or {}
      end
    end,
  })
  return {
    host = {
      interfaceStyle = function()
        return "Dark"
      end,
    },
    screen = {
      mainScreen = function()
        return "mainScreen"
      end,
    },
    alert = {
      show = function(msg)
        table.insert(world.alerts, msg)
        note("alert: %s", msg)
      end,
    },
    axuielement = {
      applicationElement = function()
        return { AXChildren = world.noList and {} or { { AXRole = "AXMenuBar" }, list } }
      end,
      observer = {
        new = function(pid)
          local observer = { pid = pid, running = false, watched = {} }
          function observer.callback(self, fn)
            self.fn = fn
          end
          function observer.addWatcher(self, element, notification)
            assert(element == list, "watching something other than the Dock's list")
            self.watched[notification] = true
          end
          function observer.start(self)
            self.running = true
          end
          function observer.stop(self)
            self.running = false
          end
          table.insert(world.observers, observer)
          return observer
        end,
      },
    },
    eventtap = {
      event = { types = { leftMouseDown = MOUSE_DOWN, leftMouseUp = MOUSE_UP } },
      new = function(_, fn)
        local tap = { fn = fn, running = false }
        function tap.start(self)
          self.running = true
        end
        function tap.stop(self)
          self.running = false
        end
        world.tap = tap
        return tap
      end,
    },
    application = {
      applicationsForBundleID = function(bundle)
        assert(bundle == "com.apple.dock", "asked for " .. bundle)
        if not world.dockPid then
          return {}
        end
        local pid = world.dockPid
        return { {
          pid = function()
            return pid
          end,
        } }
      end,
      frontmostApplication = function()
        return world.front
      end,
      watcher = {
        activated = "activated",
        new = function(fn)
          world.onApp = fn
          return { start = function() end }
        end,
      },
    },
    mouse = {
      absolutePosition = function()
        return world.pointer
      end,
      getCurrentScreen = function()
        return {
          fullFrame = function()
            return { x = 0, y = 0, w = 1920, h = 1080 }
          end,
        }
      end,
    },
    timer = {
      doAfter = function(_, fn)
        table.insert(world.timers, fn)
        return {}
      end,
      secondsSinceEpoch = function()
        return world.now
      end,
    },
    -- windowd, the daemon: a message is noted ("list", "focus 102"), and
    -- answered as world says, the windows in the order of their
    -- lastFocusOrder, the first the current one unless world.noCurrent. The
    -- reply is the table itself, which decode hands back. world.duringFocus,
    -- if set, runs once while a focus is asked for: the real port runs taps
    -- and timers as it waits.
    ipc = {
      remotePort = function()
        return {
          isValid = function()
            return true
          end,
          sendMessage = function(_, body, id)
            table.insert(world.commands, id == 1 and "list" or "focus " .. body)
            local during = id == 2 and world.duringFocus
            if during then
              world.duringFocus = nil
              during()
            end
            local failing = id == 2 and world.focusError or id == 1 and world.listError
            if failing then
              return true, { ok = false, error = failing }
            end
            local windows = { table.unpack(world.windows) }
            table.sort(windows, function(a, b)
              return a.lastFocusOrder < b.lastFocusOrder
            end)
            for i, w in ipairs(windows) do
              w.isCurrent = i == 1 and not world.noCurrent
            end
            return true, { ok = true, windows = windows, searching = false }
          end,
        }
      end,
    },
    json = {
      decode = function(reply)
        if type(reply) ~= "table" then
          error("not JSON")
        end
        return reply
      end,
    },
  }
end

-- A window as windowd lists it, of Chrome unless `extra` says; `order` is
-- its place in the daemon's order.
local function window(id, order, extra)
  local w = { id = id, lastFocusOrder = order, appBundleId = CHROME, isMinimized = false }
  for k, v in pairs(extra or {}) do
    w[k] = v
  end
  return w
end

-- Chrome in front with four windows, the pointer in a window, the Dock
-- having nothing selected.
local function load(setup)
  local fresh = {
    alerts = {},
    logged = {},
    commands = {},
    timers = {},
    observers = {},
    dockPid = 77,
    orientation = "AXHorizontalOrientation",
    front = app(CHROME, CHROME_PATH),
    pointer = IN_WINDOW,
    now = 1000,
    windows = { window(101, 0), window(102, 1), window(103, 4), window(104, 6) },
  }
  for k in pairs(world) do
    world[k] = nil
  end
  for k, v in pairs(fresh) do
    world[k] = v
  end
  for k, v in pairs(setup or {}) do
    world[k] = v
  end
  for _, name in ipairs({ "dock_cycle", "windowd", "app_watcher", "failure", "event_log" }) do
    package.loaded[name] = nil
  end
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          local line = string.format(fmt, ...)
          table.insert(world.logged, line)
          note("module: %s", line)
        end,
          "/logs/dock_cycle"
      end,
    }
  end
  _G.hs = stubHs()
  return require("dock_cycle")
end

-- The Dock selects `selected` with the pointer at `pointer`, and says so to
-- the observer of the Dock running now, if that asked to be told.
local function hover(selected, pointer)
  world.selected, world.pointer = selected, pointer
  local observer = world.observers[#world.observers]
  if observer.running and observer.watched.AXSelectedChildrenChanged then
    observer.fn()
  end
end

-- Loaded, the pointer on Chrome's icon.
local function onChrome(setup)
  load(setup)
  hover(CHROME_ICON, ON_CHROME)
end

local function mouse(kind, flags)
  return {
    getType = function()
      return kind
    end,
    getFlags = function()
      return flags or {}
    end,
    location = function()
      return world.pointer
    end,
  }
end

-- Press and release, then run what was left for after the tap: what each of
-- the two returned, true meaning the event went no further.
local function click(flags)
  assert(world.tap.running, "a click with the tap stopped")
  local down = world.tap.fn(mouse(MOUSE_DOWN, flags))
  local up = world.tap.fn(mouse(MOUSE_UP, flags))
  for _, fn in ipairs(world.timers) do
    fn()
  end
  world.timers = {}
  return down, up
end

-- A click the module leaves to whatever is under the pointer.
local function clickLeftAlone(what, flags)
  local down, up = click(flags)
  assert(down == false and up == false, what .. " was taken")
end

-- The ids brought forward so far.
local function focused()
  local ids = {}
  for _, command in ipairs(world.commands) do
    table.insert(ids, command:match("^focus (%d+)$"))
  end
  return table.concat(ids, " ")
end

-- windowd's order once 102 has come forward from 101.
local function after102()
  return { window(102, 0), window(101, 1), window(103, 4), window(104, 6) }
end

local function loggedLine(text)
  for _, line in ipairs(world.logged) do
    if line:find(text, 1, true) then
      return true
    end
  end
  return false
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

return {
  MOUSE_DOWN = MOUSE_DOWN,
  MOUSE_UP = MOUSE_UP,
  UP = UP,
  world = world,
  icon = icon,
  CHROME_PATH = CHROME_PATH,
  CHROME_ICON = CHROME_ICON,
  CHROME_ICON_HIDDEN = CHROME_ICON_HIDDEN,
  SLACK_ICON = SLACK_ICON,
  ON_CHROME = ON_CHROME,
  ON_SLACK = ON_SLACK,
  IN_WINDOW = IN_WINDOW,
  app = app,
  window = window,
  load = load,
  hover = hover,
  onChrome = onChrome,
  mouse = mouse,
  click = click,
  clickLeftAlone = clickLeftAlone,
  focused = focused,
  after102 = after102,
  loggedLine = loggedLine,
  test = test,
  note = note,
  -- The count of failed tests, said and returned.
  finish = function()
    note("%d failed", failures)
    return failures
  end,
}
