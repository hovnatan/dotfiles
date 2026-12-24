-- A fresh chrome_names_server.lua over a fake `hs` for chrome_names_test.lua: the
-- module, and the `world` it acted on (its log lines, the httpservers and
-- tasks it made).
local note = require("hud_harness").note

local function loadFresh(opts)
  opts = opts or {}
  local world = {
    now = opts.now or 1700000001,
    alerts = {},
    logs = {},
    servers = {},
    tasks = {},
    jsonDecodeMap = opts.jsonDecodeMap or {},
  }

  for _, name in ipairs({ "chrome_names_server", "chrome_names", "chrome", "event_log", "failure", "toast" }) do
    package.loaded[name] = nil
  end
  package.loaded.task_runner = require("task_runner_double").new(world)
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          local msg = string.format(fmt, ...)
          table.insert(world.logs, msg)
          note("chrome_names: %s", msg)
        end,
          "/logs/chrome_names"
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

  return require("chrome_names_server"), world
end

return { loadFresh = loadFresh }
