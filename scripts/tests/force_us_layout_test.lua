-- Run by force_us_layout_test.sh: <repo> <event log>.
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local US, RU = "com.apple.keylayout.US", "com.apple.keylayout.Russian-Phonetic"
local CAMPO = "com.apple.campo"
local world

local function load(setup)
  world = { layout = RU, sets = 0, campoPid = 10, observers = {}, alerts = {}, logged = {} }
  for k, v in pairs(setup or {}) do
    world[k] = v
  end
  for _, name in ipairs({ "force_us_layout", "app_watcher", "failure" }) do
    package.loaded[name] = nil
  end
  package.loaded.toast = {
    show = function(msg)
      table.insert(world.alerts, msg)
    end,
  }
  package.loaded.event_log = {
    new = function()
      return function(fmt, ...)
        table.insert(world.logged, string.format(fmt, ...))
        note("module: %s", world.logged[#world.logged])
      end
    end,
  }
  _G.hs = {
    keycodes = {
      currentSourceID = function(id)
        if not id then
          return world.layout
        end
        world.sets = world.sets + 1
        if world.refuse then
          return false
        end
        world.layout = id
        return true
      end,
    },
    application = {
      applicationsForBundleID = function(bundle)
        assert(bundle == CAMPO, "asked for " .. bundle)
        local pid = world.campoPid
        return pid and { {
          pid = function()
            return pid
          end,
        } } or {}
      end,
      watcher = {
        activated = "activated",
        new = function(fn)
          world.onApp = fn
          return { start = function() end }
        end,
      },
    },
    axuielement = {
      applicationElement = function(of)
        return { pid = of:pid() }
      end,
      observer = {
        new = function(pid)
          local o = { pid = pid }
          function o.callback(self, fn)
            self.fn = fn
          end
          function o.addWatcher(self, element, notification)
            assert(element.pid == pid, "an element of another process")
            self.watched = notification
          end
          function o.start(self)
            self.running = true
          end
          function o.stop(self)
            self.running = false
          end
          table.insert(world.observers, o)
          return o
        end,
      },
    },
  }
  require("force_us_layout")
end

local function switchApps()
  world.onApp("", "activated")
end

-- The panel opens in the campo running now: heard by its own observer only.
local function openSpotlight()
  for _, o in ipairs(world.observers) do
    if o.running and o.pid == world.campoPid and o.watched == "AXFocusedWindowChanged" then
      o.fn()
    end
  end
end

local failures = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  failures = failures + (ok and 0 or 1)
  note("%s: %s", ok and "PASS" or "FAIL", ok and name or name .. ": " .. tostring(err))
end

test("Spotlight opening switches", function()
  load()
  assert(world.layout == RU)
  openSpotlight()
  assert(world.layout == US)
end)

test("nothing is set when the layout is U.S. already", function()
  load({ layout = US })
  openSpotlight()
  assert(world.sets == 0)
end)

test("a restarted campo is watched from the next app switch, the old one not", function()
  load()
  world.campoPid = 20
  switchApps()
  switchApps()
  assert(#world.observers == 2 and not world.observers[1].running)
  openSpotlight()
  assert(world.layout == US)
end)

test("a campo that is not running is picked up once it is", function()
  load({ campoPid = false })
  assert(#world.observers == 0 and #world.alerts == 0)
  assert(world.logged[1]:find("not running", 1, true), "its absence is not logged")
  world.campoPid = 30
  switchApps()
  openSpotlight()
  assert(world.layout == US)
end)

test("a refused switch is alerted", function()
  load({ refuse = true })
  openSpotlight()
  assert(#world.alerts == 1 and world.alerts[1]:find("refused", 1, true), "no alert")
end)

note("%d failed", failures)
os.exit(failures == 0 and 0 or 1)
