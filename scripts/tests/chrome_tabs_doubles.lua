-- A fresh chrome_tabs.lua over a fake `hs` for the chrome_tabs_*_test.lua: the
-- module, and the `world` it acted on (its log lines, hs.settings, the
-- httpservers and tasks it made).
local note = require("hud_harness").note

local function loadFresh(opts)
  opts = opts or {}
  local world = {
    now = opts.now or 1700000001,
    settings = opts.settings or {},
    alerts = {},
    logs = {},
    servers = {},
    tasks = {},
    jsonDecodeMap = opts.jsonDecodeMap or {},
  }

  for _, name in ipairs({ "chrome_tabs", "chrome_names", "chrome", "event_log", "failure", "toast" }) do
    package.loaded[name] = nil
  end
  package.loaded.task_runner = require("task_runner_double").new(world)
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          local msg = string.format(fmt, ...)
          table.insert(world.logs, msg)
          note("chrome_tabs: %s", msg)
        end,
          "/logs/chrome_tabs"
      end,
    }
  end
  package.preload.toast = function()
    return {
      show = function(msg)
        table.insert(world.alerts, msg)
      end,
    }
  end

  _G.hs = {
    timer = {
      secondsSinceEpoch = function()
        return world.now
      end,
    },
    settings = {
      get = function(key)
        return world.settings[key]
      end,
      set = function(key, val)
        world.settings[key] = val
        world.settingsWrites = (world.settingsWrites or 0) + 1
      end,
    },
    json = {
      -- The table itself, for a test to look into.
      encode = function(value)
        return value
      end,
      decode = function(body)
        if world.jsonDecodeMap[body] ~= nil then
          return world.jsonDecodeMap[body]
        end
        error("bad json")
      end,
    },
    httpserver = {
      new = function(ssl, bonjour)
        local srv = { ssl = ssl, bonjour = bonjour, started = false, stopped = false }
        function srv:setInterface(v)
          self.interface = v
          return self
        end
        function srv:setPort(v)
          self.port = v
          return self
        end
        function srv:maxBodySize(v)
          self.maxBody = v
          return self
        end
        function srv:setCallback(fn)
          self.callback = fn
          return self
        end
        function srv:start()
          self.started = true
          return self
        end
        function srv:stop()
          self.stopped = true
          return self
        end
        table.insert(world.servers, srv)
        return srv
      end,
    },
    shutdownCallback = opts.prevShutdown,
  }

  return require("chrome_tabs"), world
end

-- A Chrome window as windowd lists it.
local function makeWindowdChrome(opts)
  return {
    id = opts.id,
    title = opts.title,
    appBundleId = "com.google.Chrome",
    appName = "Google Chrome",
    isMinimized = opts.isMinimized or false,
    isFullscreen = opts.isFullscreen or false,
    isCurrent = opts.isCurrent or false,
  }
end

return { loadFresh = loadFresh, makeWindowdChrome = makeWindowdChrome }
